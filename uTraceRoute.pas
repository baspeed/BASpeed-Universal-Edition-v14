unit uTraceRoute; // Nombre de la unidad: debe coincidir con el nombre del archivo .pas

{
  Traceroute IPv4 multiplataforma para Delphi (FMX / VCL / consola),
  con cancelación en cualquier momento.

  Todas las plataformas usan sondas ICMP Echo (igual que tracert / ping),
  sin privilegios de administrador / root:

    Windows ........ iphlpapi.dll -> IcmpSendEcho2 (asíncrono) con TTL
    Linux / Android  Socket ICMP "ping" (SOCK_DGRAM + IPPROTO_ICMP) + IP_RECVERR
    macOS / iOS .... Socket ICMP datagram (SOCK_DGRAM + IPPROTO_ICMP)

  Las llamadas son BLOQUEANTES: ejecutar siempre en un hilo (TTask / TThread)
  y refrescar la interfaz con TThread.Queue.

  CANCELACIÓN: crear un TTraceCancelToken, pasarlo a TraceRoute y llamar a
  Token.Cancel desde cualquier hilo. La traza se detiene en menos de ~50 ms
  y TraceRoute devuelve los saltos completados hasta ese momento.
  (La resolución DNS inicial del nombre de host no es interrumpible.)

  Linux: el sistema debe permitir sockets ICMP a su usuario. Si no, ejecutar:
    sudo sysctl -w net.ipv4.ping_group_range="0 2147483647"
  Android: añadir el permiso INTERNET en el proyecto.
  macOS con sandbox: activar el entitlement "com.apple.security.network.client".

  Unidad creada, depurada y optimizada por José Ignacio Legido (djnacho de bandaancha.eu)
  Esta unidad se ha creado con ayuda de la IA Claude (de Antrophic)
}

{$POINTERMATH ON} // Permite aritmética de punteros (P + n, P[i]) con PByte, PCardinal, etc.
{$IF DEFINED(MACOS) OR DEFINED(IOS)} // Si compilamos para macOS o iOS (sistemas tipo Darwin/BSD)...
  {$DEFINE TR_DARWIN} // ...definimos nuestro propio símbolo para agrupar ambos casos
{$ENDIF} // Fin del bloque condicional de Darwin

interface // Parte pública de la unidad: lo que verá quien la use

uses // Unidades necesarias en la parte pública
{$IF DEFINED(LINUX) OR DEFINED(MACOS) OR DEFINED(ANDROID)}
  Posix.Base,
{$ENDIF}
  System.SysUtils; // Exception, Format, TArray, etc.

type // Declaración de tipos públicos
  ETraceRouteError = class(Exception); // Excepción propia para errores del traceroute

  // Token de cancelación: lo crea el llamador y lo comparte con el hilo de trabajo
  TTraceCancelToken = class
  private // Parte privada de la clase
    FFlag: Integer; // 0 = en marcha, 1 = cancelado (Integer para poder usar operaciones atómicas)
  public // Parte pública de la clase
    procedure Cancel; // Solicita la cancelación; es seguro llamarlo desde cualquier hilo
    procedure Reset; // Vuelve a dejar el token en estado "no cancelado" para reutilizarlo
    function IsCancelled: Boolean; // Devuelve True si ya se pidió cancelar
  end; // Fin de la clase TTraceCancelToken

  TTraceHop = record // Un "salto" (una fila del resultado del traceroute)
    TTL: Integer; // Número de salto (1, 2, 3...) = valor TTL usado en las sondas
    Address: string;        // Dirección IP del router que respondió; '' si ninguna sonda obtuvo respuesta
    HostName: string;       // Nombre DNS inverso; solo se rellena si ResolveNames = True
    RTT: TArray<Double>;    // Tiempo de ida y vuelta en ms por cada sonda; -1 = sin respuesta
    Flags: string;          // Marcas de inalcanzable: '!N' red, '!H' host, '!P' protocolo
    Reached: Boolean;       // True si este salto es el destino (o ya no hay más camino)
  end; // Fin del registro TTraceHop

  // Tipo de callback invocado tras completar cada salto; Cancel permite abortar la traza
  TTraceHopEvent = reference to procedure(const Hop: TTraceHop; var Cancel: Boolean);

/// Traza la ruta hasta Host (nombre o IPv4). Devuelve todos los saltos completados.
/// OnHop se invoca desde el hilo que llama, tras completar cada salto.
/// Token (opcional) permite cancelar desde otro hilo en cualquier momento.
function TraceRoute(const Host: string; MaxHops: Integer = 30; // Destino y máximo de saltos (30 por defecto)
  ProbesPerHop: Integer = 3; TimeoutMs: Integer = 2000; // Sondas por salto y timeout por sonda en ms
  ResolveNames: Boolean = False; const OnHop: TTraceHopEvent = nil; // DNS inverso y callback por salto
  const Token: TTraceCancelToken = nil): TArray<TTraceHop>; // Token de cancelación; devuelve la lista de saltos

implementation // Parte privada: aquí está toda la implementación

uses // Unidades usadas solo internamente
  System.SyncObjs, // TInterlocked: operaciones atómicas para el token entre hilos
  System.Diagnostics // TStopwatch para medir tiempos con precisión
  {$IFDEF MSWINDOWS}, Winapi.Windows, Winapi.Winsock{$ENDIF}; // Solo en Windows: API Win32 y Winsock (DNS)

const // Constantes comunes a todas las plataformas
  CancelSliceMs = 50; // Las esperas se trocean en tramos de 50 ms para comprobar la cancelación

{ ------------------------------------------------------------------------ }
{ Token de cancelación                                                      }
{ ------------------------------------------------------------------------ }

procedure TTraceCancelToken.Cancel; // Marca el token como cancelado
begin // Inicio
  TInterlocked.Exchange(FFlag, 1); // Escritura atómica: visible de inmediato para el hilo de trabajo
end; // Fin de Cancel

procedure TTraceCancelToken.Reset; // Reinicia el token
begin // Inicio
  TInterlocked.Exchange(FFlag, 0); // Escritura atómica del valor "no cancelado"
end; // Fin de Reset

function TTraceCancelToken.IsCancelled: Boolean; // Consulta si se ha cancelado
begin // Inicio
  Result := TInterlocked.CompareExchange(FFlag, 0, 0) <> 0; // Lectura atómica (no modifica el valor porque compara 0 con 0)
end; // Fin de IsCancelled

function Cancelled(const Token: TTraceCancelToken): Boolean; inline; // Auxiliar que tolera Token = nil
begin // Inicio
  Result := (Token <> nil) and Token.IsCancelled; // Si no hay token, nunca se cancela
end; // Fin de Cancelled

{ ------------------------------------------------------------------------ }
{ Utilidades comunes                                                        }
{ ------------------------------------------------------------------------ }

function TryParseIPv4(const S: string; out Addr: Cardinal): Boolean; // Intenta convertir "a.b.c.d" a un entero de 32 bits
var // Variables locales
  P: TArray<string>; // Las 4 partes del texto separadas por puntos
  I, V: Integer; // Índice de bucle y valor numérico de cada parte
  B: array[0..3] of Byte; // Los 4 octetos ya convertidos
begin // Inicio del cuerpo
  Result := False; // Por defecto: no es una IPv4 válida
  P := S.Split(['.']); // Separamos el texto por los puntos
  if Length(P) <> 4 then Exit; // Una IPv4 debe tener exactamente 4 partes
  for I := 0 to 3 do // Recorremos cada octeto
  begin // Inicio del bucle
    if not TryStrToInt(P[I], V) or (V < 0) or (V > 255) then Exit; // Debe ser número entre 0 y 255
    B[I] := V; // Guardamos el octeto
  end; // Fin del bucle
  // Orden de red tal como se almacena en memoria (equipos little-endian)
  Addr := Cardinal(B[0]) or (Cardinal(B[1]) shl 8) or // Primer octeto en el byte bajo, segundo desplazado 8 bits...
          (Cardinal(B[2]) shl 16) or (Cardinal(B[3]) shl 24); // ...tercero 16 bits y cuarto 24 bits
  Result := True; // Conversión correcta
end; // Fin de TryParseIPv4

function AddrToStr(A: Cardinal): string; // Convierte el entero de 32 bits de nuevo a texto "a.b.c.d"
begin // Inicio
  Result := Format('%d.%d.%d.%d', // Plantilla con 4 números separados por puntos
    [A and $FF, (A shr 8) and $FF, (A shr 16) and $FF, (A shr 24) and $FF]); // Extrae cada byte, del bajo al alto
end; // Fin de AddrToStr

function FlagsFromUnreachCode(Code: Integer): string; // Traduce un código ICMP "inalcanzable" a una marca estilo traceroute
begin // Inicio
  case Code of // Según el código ICMP tipo 3
    0: Result := '!N'; // Red inalcanzable
    1: Result := '!H'; // Host inalcanzable
    2: Result := '!P'; // Protocolo inalcanzable
    13: Result := '!X'; // Comunicación prohibida administrativamente (filtrado)
  else // Cualquier otro código
    Result := '!' + IntToStr(Code); // Mostramos el número tal cual
  end; // Fin del case
end; // Fin de FlagsFromUnreachCode

{$IFDEF MSWINDOWS} // ===== A partir de aquí, código solo para Windows =====
{ ======================================================================== }
{ WINDOWS                                                                   }
{ ======================================================================== }

type // Tipos específicos de Windows
  TIPOptionInformation = record // Opciones IP de la petición (equivale a IP_OPTION_INFORMATION de C)
    Ttl, Tos, Flags, OptionsSize: Byte; // TTL, tipo de servicio, banderas y tamaño de opciones
    OptionsData: PByte; // Puntero a opciones adicionales (no lo usamos)
  end; // Fin del registro

  TIcmpEchoReply = record // Estructura de respuesta de IcmpSendEcho (ICMP_ECHO_REPLY de C)
    Address: Cardinal; // IP de quien respondió (el router o el destino)
    Status: Cardinal; // Código de estado de la respuesta
    RoundTripTime: Cardinal; // Tiempo de ida y vuelta en ms según Windows
    DataSize: Word; // Tamaño de los datos devueltos
    Reserved: Word; // Campo reservado
    Data: Pointer; // Puntero a los datos devueltos
    Options: TIPOptionInformation; // Opciones IP de la respuesta
  end; // Fin del registro
  PIcmpEchoReply = ^TIcmpEchoReply; // Puntero al registro anterior

  TProbeCtx = record // Contexto de sondeo: todo lo que se reutiliza entre sondas
    H: THandle; // Manejador ICMP de Windows
    Ev: THandle; // Evento que Windows activa cuando llega la respuesta (modo asíncrono)
    Reply: Pointer; // Buffer de respuesta en memoria dinámica (debe sobrevivir a una cancelación)
    Pending: Boolean; // True si hay una petición enviada cuya respuesta aún no se ha recogido
    Dest: Cardinal; // IP de destino (orden de red)
    Id: Word; // Identificador de la traza (no se usa en Windows, se mantiene por simetría)
  end; // Fin del registro

const // Constantes de estado ICMP de Windows
  IP_SUCCESS = 0; // Éxito: respuesta del destino
  IP_DEST_NET_UNREACHABLE = 11002; // Red de destino inalcanzable
  IP_DEST_HOST_UNREACHABLE = 11003; // Host de destino inalcanzable
  IP_DEST_PROT_UNREACHABLE = 11004; // Protocolo de destino inalcanzable
  IP_TTL_EXPIRED_TRANSIT = 11013; // TTL agotado en tránsito: respuesta de un router intermedio
  ReplyBufSize = 512; // Tamaño del buffer de respuesta (de sobra para ICMP_ECHO_REPLY + datos + cabeceras)

function IcmpCreateFile: THandle; stdcall; external 'iphlpapi.dll'; // Crea un manejador para enviar ICMP
function IcmpCloseHandle(H: THandle): BOOL; stdcall; external 'iphlpapi.dll'; // Cierra ese manejador (y cancela peticiones pendientes)
function IcmpSendEcho2(IcmpHandle: THandle; Event: THandle; // Versión asíncrona de IcmpSendEcho: manejador y evento a activar al terminar
  ApcRoutine: Pointer; ApcContext: Pointer; // Rutina APC alternativa al evento (no la usamos: nil)
  DestinationAddress: Cardinal; // IP de destino
  RequestData: Pointer; RequestSize: Word; RequestOptions: Pointer; // Datos a enviar, su tamaño y las opciones (aquí va el TTL)
  ReplyBuffer: Pointer; ReplySize: DWORD; Timeout: DWORD): DWORD; // Buffer para la respuesta, su tamaño y timeout en ms
  stdcall; external 'iphlpapi.dll'; // Convención stdcall, importada de iphlpapi.dll
function IcmpParseReplies(ReplyBuffer: Pointer; ReplySize: DWORD): DWORD; // Interpreta el buffer tras completarse la petición asíncrona
  stdcall; external 'iphlpapi.dll'; // Devuelve el número de respuestas válidas (0 = timeout o error)

var // Variables globales de la unidad
  GWSAData: TWSAData; // Datos devueltos al iniciar Winsock
  GWSAOk: Boolean = False; // Indica si Winsock se inició correctamente

function HostByName(const Name: string; out Addr: Cardinal): Boolean; // Resuelve un nombre DNS a IPv4 (Windows)
var // Variables locales
  H: PHostEnt; // Puntero al resultado de gethostbyname
  U: AnsiString; // El nombre convertido a ANSI, que es lo que espera la API
begin // Inicio
  U := AnsiString(Name); // Convertimos el nombre a AnsiString
  H := gethostbyname(PAnsiChar(U)); // Consultamos el DNS
  Result := (H <> nil) and (H^.h_addrtype = AF_INET) and // Debe haber resultado y ser de tipo IPv4
            (H^.h_addr_list <> nil) and (H^.h_addr_list^ <> nil); // Y la lista de direcciones debe tener al menos una
  if Result then // Si todo fue bien...
    Addr := PCardinal(H^.h_addr_list^)^; // ...leemos la primera dirección (4 bytes)
end; // Fin de HostByName

function HostByAddr(Addr: Cardinal): string; // DNS inverso: de IP a nombre (Windows)
var // Variables locales
  H: PHostEnt; // Puntero al resultado
begin // Inicio
  Result := ''; // Por defecto, sin nombre
  H := gethostbyaddr(@Addr, 4, AF_INET); // Consultamos el nombre de esa IP de 4 bytes
  if H <> nil then // Si hay respuesta...
    Result := string(AnsiString(H^.h_name)); // ...devolvemos el nombre como string
end; // Fin de HostByAddr

procedure OpenProbe(var C: TProbeCtx); // Prepara los recursos de sondeo (Windows)
begin // Inicio
  C.H := IcmpCreateFile; // Pedimos un manejador ICMP al sistema
  if C.H = INVALID_HANDLE_VALUE then // Si falló...
    raise ETraceRouteError.Create('No se pudo crear el manejador ICMP'); // ...lanzamos error
  C.Ev := CreateEvent(nil, True, False, nil); // Evento de reinicio manual, inicialmente no señalado
  if C.Ev = 0 then // Si no se pudo crear el evento...
  begin // Inicio
    IcmpCloseHandle(C.H); // ...liberamos el manejador ICMP ya creado...
    C.H := INVALID_HANDLE_VALUE; // ...lo marcamos como inválido para que CloseProbe no lo cierre de nuevo...
    raise ETraceRouteError.Create('No se pudo crear el evento de espera'); // ...y avisamos del error
  end; // Fin
  GetMem(C.Reply, ReplyBufSize); // Reservamos el buffer de respuesta en memoria dinámica
  C.Pending := False; // Aún no hay ninguna petición en vuelo
end; // Fin de OpenProbe

procedure CloseProbe(var C: TProbeCtx); // Libera los recursos de sondeo (Windows)
var // Variables locales
  CanFree: Boolean; // Indica si es seguro liberar el buffer y el evento
begin // Inicio
  if C.H <> INVALID_HANDLE_VALUE then // Si el manejador es válido...
    IcmpCloseHandle(C.H); // ...lo cerramos: esto cancela cualquier petición que siguiera pendiente
  CanFree := True; // En principio se puede liberar todo
  if C.Pending then // Si quedó una petición en vuelo (por cancelación)...
    CanFree := WaitForSingleObject(C.Ev, 500) = WAIT_OBJECT_0; // ...esperamos hasta 500 ms a que Windows confirme que terminó con el buffer
  if CanFree then // Solo si Windows ya no va a escribir en el buffer...
  begin // Inicio
    if C.Ev <> 0 then CloseHandle(C.Ev); // ...cerramos el evento...
    if C.Reply <> nil then FreeMem(C.Reply); // ...y liberamos el buffer
  end; // Fin (si no era seguro, se "pierden" unos bytes a propósito para evitar corrupción de memoria)
  C.Pending := False; // Dejamos el contexto limpio
end; // Fin de CloseProbe

function ProbeOnce(var C: TProbeCtx; TTL, Seq, TimeoutMs: Integer; // Envía UNA sonda: contexto, TTL, nº de secuencia y timeout
  const Token: TTraceCancelToken; // Token de cancelación (puede ser nil)
  out FromAddr: Cardinal; out Reached: Boolean; out Flags: string; // Salidas: quién respondió, si es destino, marcas
  out Rtt: Double): Boolean; // Tiempo medido; el resultado indica si hubo respuesta
var // Variables locales
  Opt: TIPOptionInformation; // Opciones IP con el TTL a usar
  Payload: array[0..31] of Byte; // Datos de relleno del ping (32 bytes)
  R: PIcmpEchoReply; // Puntero para interpretar el buffer como respuesta
  SW: TStopwatch; // Cronómetro para medir el RTT
  Wait: DWORD; // Resultado de cada espera sobre el evento
begin // Inicio
  Result := False; // Por defecto: sin respuesta
  Reached := False; // Por defecto: no es el destino
  Flags := ''; // Sin marcas
  FromAddr := 0; // Sin dirección
  Rtt := -1; // Sin tiempo
  if Cancelled(Token) then Exit; // Si ya está cancelado, ni siquiera enviamos la sonda
  FillChar(Payload, SizeOf(Payload), Ord('a')); // Rellenamos los datos con la letra 'a' (como el ping de Windows)
  FillChar(Opt, SizeOf(Opt), 0); // Ponemos las opciones a cero
  Opt.Ttl := TTL; // Fijamos el TTL de esta sonda: es la clave del traceroute
  ResetEvent(C.Ev); // Dejamos el evento en estado "no señalado" antes de cada envío
  SW := TStopwatch.StartNew; // Arrancamos el cronómetro
  if (IcmpSendEcho2(C.H, C.Ev, nil, nil, C.Dest, @Payload, SizeOf(Payload), // Enviamos el Echo Request SIN bloquear: Windows activará C.Ev al terminar...
        @Opt, C.Reply, ReplyBufSize, TimeoutMs) = 0) and // ...usando nuestro buffer dinámico. En modo asíncrono devuelve 0...
     (GetLastError <> ERROR_IO_PENDING) then // ...y el error ERROR_IO_PENDING significa "petición en curso" (caso normal)
    Exit; // Cualquier otro error: no hay petición en vuelo, tratamos la sonda como "sin respuesta"
  C.Pending := True; // Hay una petición en vuelo cuyo buffer Windows aún puede escribir
  while True do // Esperamos en tramos cortos para poder reaccionar a la cancelación
  begin // Inicio del bucle de espera
    Wait := WaitForSingleObject(C.Ev, CancelSliceMs); // Esperamos hasta 50 ms a que Windows señale el evento
    if Wait = WAIT_OBJECT_0 then Break; // Evento señalado: la petición terminó (respuesta o timeout)
    if Wait <> WAIT_TIMEOUT then Exit; // Fallo inesperado de la espera: salimos (Pending sigue True, CloseProbe lo gestiona)
    if Cancelled(Token) then Exit; // Se pidió cancelar: salimos al instante (Pending sigue True; CloseProbe cancelará la petición)
    if SW.ElapsedMilliseconds > Int64(TimeoutMs) + 1000 then Exit; // Seguro anti-bloqueo: si Windows no señala pasado el timeout + 1 s, salimos
  end; // Fin del bucle de espera
  C.Pending := False; // La petición terminó: el buffer ya es nuestro otra vez
  if IcmpParseReplies(C.Reply, ReplyBufSize) = 0 then // Interpretamos el buffer; 0 respuestas = timeout o error
    Exit; // Sin respuesta
  Rtt := SW.Elapsed.TotalMilliseconds; // Guardamos el tiempo transcurrido en ms
  R := PIcmpEchoReply(C.Reply); // Interpretamos el buffer como estructura de respuesta
  case R^.Status of // Según el estado devuelto por Windows
    IP_SUCCESS: // El destino respondió
      Reached := True; // Hemos llegado
    IP_TTL_EXPIRED_TRANSIT: // Un router intermedio descartó el paquete por TTL agotado
      ; // Es un salto normal: no hay que hacer nada más
    IP_DEST_NET_UNREACHABLE: // Red inalcanzable
      begin Reached := True; Flags := '!N'; end; // Fin de camino, con marca !N
    IP_DEST_HOST_UNREACHABLE: // Host inalcanzable
      begin Reached := True; Flags := '!H'; end; // Fin de camino, con marca !H
    IP_DEST_PROT_UNREACHABLE: // Protocolo inalcanzable
      begin Reached := True; Flags := '!P'; end; // Fin de camino, con marca !P
  else // Cualquier otro estado
    Exit; // Timeout u otro estado sin información útil: lo tratamos como "sin respuesta"
  end; // Fin del case
  FromAddr := R^.Address; // Anotamos quién respondió
  Result := True; // Hubo respuesta válida
end; // Fin de ProbeOnce (Windows)

{$ELSE} // ===== Si NO es Windows: Linux, Android, macOS, iOS =====
{ ======================================================================== }
{ POSIX COMUN (Linux, Android, macOS, iOS)                                  }
{ ======================================================================== }

const
  // Estas constantes no se definen porque ya existen dentro de la unidad Posix.Base de Delphi
  // Constantes comunes a los sistemas POSIX
  //{$IF DEFINED(ANDROID)} // En Android...
  //libc = 'libc.so'; // ...la librería C se llama libc.so
  //{$ELSEIF DEFINED(LINUX)} // En Linux...
  //libc = 'libc.so.6'; // ...se llama libc.so.6 (glibc)
  //{$ELSE} // En macOS / iOS...
  //libc = 'libc.dylib'; // ...se llama libc.dylib
  //{$ENDIF} // Fin de la selección de libc

  AF_INET = 2; // Familia de direcciones IPv4
  SOCK_DGRAM = 2; // Tipo de socket de datagramas
  IPPROTO_IP = 0; // Nivel de opciones IP (también usado como SOL_IP en Linux)
  IPPROTO_ICMP = 1; // Protocolo ICMP
  POLLIN = 1; // poll: hay datos para leer
  POLLERR = 8; // poll: hay un error pendiente en el socket
  {$IFDEF TR_DARWIN} // Valores propios de macOS / iOS
  IP_TTL = 4; // Número de opción IP_TTL en BSD/Darwin
  {$ELSE} // Valores propios de Linux / Android
  IP_TTL = 2; // Número de opción IP_TTL en Linux
  IP_RECVERR = 11; // Activa la cola de errores ICMP en el socket
  MSG_ERRQUEUE = $2000; // Flag de recvmsg: leer de la cola de errores
  MSG_DONTWAIT = $40; // Flag de recvmsg: no bloquear si no hay datos
  SO_EE_ORIGIN_LOCAL = 1; // El error se originó en este equipo
  SO_EE_ORIGIN_ICMP = 2; // El error vino de un mensaje ICMP remoto
  {$ENDIF} // Fin de constantes específicas

type // Tipos POSIX
  {$IFDEF TR_DARWIN} // sockaddr_in en macOS / iOS (con campo de longitud)
  TSockAddrIn = record // Dirección de socket IPv4
    Len, Family: Byte; // Longitud de la estructura y familia (1 byte cada una)
    Port: Word; // Puerto en orden de red
    Addr: Cardinal; // Dirección IPv4
    Zero: array[0..7] of Byte; // Relleno a 16 bytes
  end; // Fin del registro
  {$ELSE} // sockaddr_in en Linux / Android (sin campo de longitud)
  TSockAddrIn = record // Dirección de socket IPv4
    Family: Word; // Familia (2 bytes)
    Port: Word; // Puerto en orden de red
    Addr: Cardinal; // Dirección IPv4
    Zero: array[0..7] of Byte; // Relleno a 16 bytes
  end; // Fin del registro
  {$ENDIF} // Fin de la selección
  PSockAddrIn = ^TSockAddrIn; // Puntero a dirección de socket

  TPollFD = record // Estructura pollfd de C
    fd: Integer; // Descriptor de socket a vigilar
    events: SmallInt; // Eventos que nos interesan
    revents: SmallInt; // Eventos ocurridos (los rellena el sistema)
  end; // Fin del registro

  THostEntP = record // Estructura hostent de C (resultado de gethostbyname)
    h_name: PAnsiChar; // Nombre oficial del host
    h_aliases: PPAnsiChar; // Lista de alias
    h_addrtype: Integer; // Tipo de dirección (AF_INET)
    h_length: Integer; // Longitud de cada dirección en bytes
    h_addr_list: PPAnsiChar; // Lista de direcciones
  end; // Fin del registro
  PHostEntP = ^THostEntP; // Puntero a hostent

  TProbeCtx = record // Contexto de sondeo (POSIX)
    Sock: Integer; // Descriptor del socket
    Dest: Cardinal; // IP de destino (orden de red)
    Id: Word; // Identificador único de esta traza
  end; // Fin del registro

function c_socket(Domain, SockType, Protocol: Integer): Integer; // Crea un socket
  cdecl; external libc name 'socket'; // Importada de la libc con el nombre C "socket"
function c_close(Fd: Integer): Integer; // Cierra un descriptor
  cdecl; external libc name 'close'; // Importada de la libc
function c_setsockopt(Fd, Level, OptName: Integer; OptVal: Pointer; // Cambia una opción del socket: descriptor, nivel, opción, valor...
  OptLen: Cardinal): Integer; cdecl; external libc name 'setsockopt'; // ...y su tamaño
function c_sendto(Fd: Integer; Buf: Pointer; Len: NativeUInt; Flags: Integer; // Envía un datagrama: descriptor, datos, longitud, flags...
  Addr: Pointer; AddrLen: Cardinal): NativeInt; cdecl; external libc name 'sendto'; // ...destino y su tamaño
function c_recvfrom(Fd: Integer; Buf: Pointer; Len: NativeUInt; Flags: Integer; // Recibe un datagrama: descriptor, buffer, tamaño, flags...
  Addr: Pointer; AddrLen: PCardinal): NativeInt; cdecl; external libc name 'recvfrom'; // ...dirección del remitente y su tamaño
function c_poll(var Fds: TPollFD; NFds: Cardinal; Timeout: Integer): Integer; // Espera eventos en sockets con timeout en ms
  cdecl; external libc name 'poll'; // Importada de la libc
function c_gethostbyname(Name: PAnsiChar): PHostEntP; // Resolución DNS directa
  cdecl; external libc name 'gethostbyname'; // Importada de la libc
function c_gethostbyaddr(Addr: Pointer; Len: Cardinal; AType: Integer): PHostEntP; // Resolución DNS inversa
  cdecl; external libc name 'gethostbyaddr'; // Importada de la libc

function HostByName(const Name: string; out Addr: Cardinal): Boolean; // Nombre -> IPv4 (POSIX)
var // Variables locales
  H: PHostEntP; // Resultado de la consulta
  U: UTF8String; // Nombre en UTF-8, que es lo que espera la libc
begin // Inicio
  U := UTF8String(Name); // Convertimos el nombre a UTF-8
  H := c_gethostbyname(PAnsiChar(U)); // Consultamos el DNS
  Result := (H <> nil) and (H^.h_addrtype = AF_INET) and // Debe haber resultado y ser IPv4
            (H^.h_addr_list <> nil) and (H^.h_addr_list^ <> nil); // Con al menos una dirección
  if Result then // Si todo fue bien...
    Addr := PCardinal(H^.h_addr_list^)^; // ...tomamos la primera dirección
end; // Fin de HostByName

function HostByAddr(Addr: Cardinal): string; // IPv4 -> nombre (POSIX)
var // Variables locales
  H: PHostEntP; // Resultado de la consulta
begin // Inicio
  Result := ''; // Por defecto, sin nombre
  H := c_gethostbyaddr(@Addr, 4, AF_INET); // Consultamos el nombre de esa IP
  if (H <> nil) and (H^.h_name <> nil) then // Si hay respuesta con nombre...
    Result := string(UTF8String(H^.h_name)); // ...lo devolvemos como string
end; // Fin de HostByAddr

procedure SetTTL(Sock, TTL: Integer); // Fija el TTL de los paquetes que enviará el socket
begin // Inicio
  c_setsockopt(Sock, IPPROTO_IP, IP_TTL, @TTL, SizeOf(TTL)); // Opción IP_TTL a nivel IP
end; // Fin de SetTTL

function MakeDest(Addr: Cardinal; Port: Word): TSockAddrIn; // Construye una dirección de socket de destino
begin // Inicio
  FillChar(Result, SizeOf(Result), 0); // Ponemos todo a cero
  {$IFDEF TR_DARWIN} // En macOS / iOS...
  Result.Len := SizeOf(TSockAddrIn); // ...hay que indicar la longitud...
  Result.Family := AF_INET; // ...y la familia IPv4
  {$ELSE} // En Linux / Android...
  Result.Family := AF_INET; // ...basta con la familia IPv4
  {$ENDIF} // Fin de la selección
  Result.Port := Swap(Port); // htons: pasa el puerto a orden de red (big-endian)
  Result.Addr := Addr; // Dirección IP de destino
end; // Fin de MakeDest

{$IFDEF TR_DARWIN} // ===== Código solo para macOS / iOS =====
{ ======================================================================== }
{ macOS / iOS: ICMP datagram socket                                         }
{ ======================================================================== }

procedure OpenProbe(var C: TProbeCtx); // Abre el socket ICMP (macOS / iOS)
begin // Inicio
  C.Sock := c_socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP); // Socket ICMP de datagramas: permitido sin ser root
  if C.Sock < 0 then // Si devuelve negativo, falló
    raise ETraceRouteError.Create('No se pudo crear el socket ICMP'); // Lanzamos error
end; // Fin de OpenProbe

procedure CloseProbe(var C: TProbeCtx); // Cierra el socket (macOS / iOS)
begin // Inicio
  if C.Sock >= 0 then // Si el socket es válido...
    c_close(C.Sock); // ...lo cerramos
end; // Fin de CloseProbe

function IcmpChecksum(P: PByte; Len: Integer): Word; // Calcula el checksum ICMP (complemento a uno de 16 bits)
var // Variables locales
  Sum: Cardinal; // Acumulador de 32 bits
  I: Integer; // Índice sobre los bytes
begin // Inicio
  Sum := 0; // Empezamos en cero
  I := 0; // Primer byte
  while I + 1 < Len do // Mientras queden pares de bytes completos
  begin // Inicio del bucle
    Sum := Sum + (Cardinal(P[I]) shl 8) + P[I + 1]; // Sumamos la palabra de 16 bits (big-endian)
    Inc(I, 2); // Avanzamos dos bytes
  end; // Fin del bucle
  if I < Len then // Si la longitud es impar queda un byte suelto...
    Sum := Sum + (Cardinal(P[I]) shl 8); // ...lo sumamos como si tuviera un cero detrás
  while (Sum shr 16) <> 0 do // Mientras haya acarreo en los 16 bits altos...
    Sum := (Sum and $FFFF) + (Sum shr 16); // ...lo plegamos sobre los 16 bits bajos
  Result := Word(not Sum); // Complemento a uno del resultado: es el checksum
end; // Fin de IcmpChecksum

function ProbeOnce(var C: TProbeCtx; TTL, Seq, TimeoutMs: Integer; // Envía UNA sonda ICMP (macOS / iOS)
  const Token: TTraceCancelToken; // Token de cancelación (puede ser nil)
  out FromAddr: Cardinal; out Reached: Boolean; out Flags: string; // Salidas: quién respondió, si es destino, marcas
  out Rtt: Double): Boolean; // Tiempo medido; el resultado indica si hubo respuesta
var // Variables locales
  Pkt: array[0..39] of Byte; // Paquete ICMP a enviar (8 de cabecera + 32 de datos)
  Buf: array[0..1499] of Byte; // Buffer de recepción (tamaño de una trama Ethernet)
  Dst, Src: TSockAddrIn; // Dirección de destino y dirección del remitente
  SrcLen: Cardinal; // Tamaño de la dirección del remitente
  Pfd: TPollFD; // Estructura para esperar con poll
  SW: TStopwatch; // Cronómetro
  Remain, Slice, PollRes: Integer; // Tiempo restante total, tramo de espera actual y resultado de poll
  Ihl, Ihl2, O, T, I: Integer; // Longitudes de cabeceras IP, offset, tipo ICMP, índice
  N: NativeInt; // Bytes recibidos
  Ck: Word; // Checksum calculado

  function BE16(Off: Integer): Word; // Función local: lee 16 bits big-endian de Buf en la posición Off
  begin // Inicio
    Result := (Word(Buf[Off]) shl 8) or Buf[Off + 1]; // Byte alto desplazado + byte bajo
  end; // Fin de BE16

begin // Inicio del cuerpo de ProbeOnce
  Result := False; // Por defecto: sin respuesta
  Reached := False; // No es el destino
  Flags := ''; // Sin marcas
  FromAddr := 0; // Sin dirección
  Rtt := -1; // Sin tiempo
  if Cancelled(Token) then Exit; // Si ya está cancelado, ni siquiera enviamos la sonda

  SetTTL(C.Sock, TTL); // Fijamos el TTL de esta sonda
  FillChar(Pkt, SizeOf(Pkt), 0); // Paquete a cero
  Pkt[0] := 8;                       // Tipo 8 = Echo Request
  Pkt[4] := C.Id shr 8;  Pkt[5] := C.Id and $FF; // Identificador (big-endian) en bytes 4-5
  Pkt[6] := Seq shr 8;   Pkt[7] := Seq and $FF; // Número de secuencia (big-endian) en bytes 6-7
  for I := 8 to High(Pkt) do Pkt[I] := Byte(I); // Datos de relleno: valores crecientes
  Ck := IcmpChecksum(@Pkt[0], SizeOf(Pkt)); // Calculamos el checksum con el campo a cero
  Pkt[2] := Ck shr 8;  Pkt[3] := Ck and $FF; // Lo insertamos en los bytes 2-3

  Dst := MakeDest(C.Dest, 0); // Dirección de destino (ICMP no usa puerto)
  SW := TStopwatch.StartNew; // Arrancamos el cronómetro
  if c_sendto(C.Sock, @Pkt, SizeOf(Pkt), 0, @Dst, SizeOf(Dst)) < 0 then // Enviamos el paquete
    raise ETraceRouteError.Create('Error al enviar la sonda ICMP'); // Si falla, error

  while True do // Bucle de espera: puede haber ICMP ajenos que debemos descartar
  begin // Inicio del bucle
    if Cancelled(Token) then Exit; // En cada vuelta comprobamos si se pidió cancelar
    Remain := TimeoutMs - Round(SW.Elapsed.TotalMilliseconds); // Tiempo que queda hasta el timeout
    if Remain <= 0 then Exit; // Si se agotó, devolvemos "sin respuesta"
    Slice := Remain; // Esperaremos como máximo lo que queda...
    if Slice > CancelSliceMs then Slice := CancelSliceMs; // ...pero nunca más de 50 ms seguidos, para poder reaccionar a la cancelación
    Pfd.fd := C.Sock;  Pfd.events := POLLIN;  Pfd.revents := 0; // Vigilamos lectura en nuestro socket
    PollRes := c_poll(Pfd, 1, Slice); // Esperamos solo un tramo corto
    if PollRes < 0 then Exit; // Error de poll: salimos como "sin respuesta"
    if PollRes = 0 then Continue; // Tramo agotado sin datos: volvemos arriba (comprueba cancelación y tiempo restante)

    SrcLen := SizeOf(Src); // Indicamos el tamaño disponible para la dirección del remitente
    N := c_recvfrom(C.Sock, @Buf, SizeOf(Buf), 0, @Src, @SrcLen); // Leemos el datagrama recibido
    if N < 28 then Continue; // Menor que IP (20) + ICMP (8): no sirve
    Ihl := (Buf[0] and $0F) * 4;       // Longitud de la cabecera IP en bytes (el buffer la incluye)
    if N < Ihl + 8 then Continue; // Debe caber al menos una cabecera ICMP
    T := Buf[Ihl]; // Tipo del mensaje ICMP

    case T of // Según el tipo ICMP
      0: // Echo Reply: respuesta del destino
        if (BE16(Ihl + 4) = C.Id) and (BE16(Ihl + 6) = Seq) then // Comprobamos que es la respuesta a NUESTRA sonda
        begin // Inicio
          Reached := True; // Hemos llegado al destino
          FromAddr := Src.Addr; // Quién respondió
          Rtt := SW.Elapsed.TotalMilliseconds; // Tiempo transcurrido
          Exit(True); // Hubo respuesta
        end; // Fin
      3, 11: // 3 = Inalcanzable, 11 = TTL excedido: incluyen la cabecera original
        begin // Inicio
          O := Ihl + 8; // Offset donde empieza el paquete original incrustado
          if N < O + 28 then Continue; // Debe contener cabecera IP (20) + 8 bytes de ICMP
          Ihl2 := (Buf[O] and $0F) * 4; // Longitud de la cabecera IP original
          if (Buf[O + 9] <> IPPROTO_ICMP) or (N < O + Ihl2 + 8) then Continue; // Debe ser un paquete ICMP nuestro y completo
          if (BE16(O + Ihl2 + 4) <> C.Id) or (BE16(O + Ihl2 + 6) <> Seq) then Continue; // Id y secuencia deben ser los nuestros
          FromAddr := Src.Addr; // Quién envió el aviso (el router)
          Rtt := SW.Elapsed.TotalMilliseconds; // Tiempo transcurrido
          if T = 3 then // Si es "inalcanzable"...
          begin // Inicio
            Reached := True; // ...no hay más camino
            Flags := FlagsFromUnreachCode(Buf[Ihl + 1]); // Marca según el código ICMP
          end; // Fin
          Exit(True); // Hubo respuesta
        end; // Fin
    end; // Fin del case
  end; // Fin del bucle de espera
end; // Fin de ProbeOnce (macOS / iOS)

{$ELSE} // ===== Código solo para Linux / Android =====
{ ======================================================================== }
{ Linux / Android: ICMP "ping" socket + IP_RECVERR                          }
{ ======================================================================== }

type // Tipos para recvmsg y la cola de errores
  TIOVec = record // Estructura iovec de C: un bloque de memoria
    Base: Pointer; // Dirección del bloque
    Len: NativeUInt; // Tamaño del bloque
  end; // Fin del registro
  PIOVec = ^TIOVec; // Puntero a iovec

  TMsgHdr = record // Estructura msghdr de C, usada por recvmsg
    Name: Pointer; // Dirección asociada al mensaje (no la usamos: nil)
    NameLen: Cardinal; // Tamaño de esa dirección
    IOV: PIOVec; // Lista de bloques donde recibir los datos
    IOVLen: NativeUInt; // Número de bloques
    Control: Pointer; // Zona de datos auxiliares (aquí llegan los errores ICMP)
    ControlLen: NativeUInt; // Tamaño de esa zona
    Flags: Integer; // Flags devueltos por el sistema
  end; // Fin del registro

  TCMsgHdr = record // Cabecera de un mensaje de control (cmsghdr de C)
    Len: NativeUInt; // Longitud total del mensaje de control
    Level: Integer; // Nivel de protocolo (IPPROTO_IP)
    Typ: Integer; // Tipo de mensaje (IP_RECVERR)
  end; // Fin del registro
  PCMsgHdr = ^TCMsgHdr; // Puntero a cmsghdr

  TSockExtErr = record // Estructura sock_extended_err de Linux: descripción del error
    ee_errno: Cardinal; // Código errno del error
    ee_origin: Byte; // Origen: local o ICMP
    ee_type: Byte; // Tipo del mensaje ICMP
    ee_code: Byte; // Código del mensaje ICMP
    ee_pad: Byte; // Relleno
    ee_info: Cardinal; // Información adicional
    ee_data: Cardinal; // Datos adicionales
  end; // Fin del registro
  PSockExtErr = ^TSockExtErr; // Puntero a sock_extended_err

function c_recvmsg(Fd: Integer; var Msg: TMsgHdr; Flags: Integer): NativeInt; // Recibe un mensaje con datos auxiliares
  cdecl; external libc name 'recvmsg'; // Importada de la libc

function CmsgAlign(L: NativeUInt): NativeUInt; inline; // Redondea una longitud al múltiplo de alineación de cmsg
begin // Inicio
  Result := (L + SizeOf(NativeUInt) - 1) and not NativeUInt(SizeOf(NativeUInt) - 1); // Sube al siguiente múltiplo del tamaño de puntero
end; // Fin de CmsgAlign

procedure OpenProbe(var C: TProbeCtx); // Abre el socket ICMP con cola de errores (Linux / Android)
var // Variables locales
  One: Integer; // Valor 1 para activar la opción
begin // Inicio
  C.Sock := c_socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP); // Socket ICMP "ping": permite enviar Echo sin ser root
  if C.Sock < 0 then // Si el sistema no lo permite...
    raise ETraceRouteError.Create('No se pudo crear el socket ICMP. En Linux ejecute: ' + // ...explicamos cómo habilitarlo...
      'sudo sysctl -w net.ipv4.ping_group_range="0 2147483647"'); // ...con el ajuste del kernel que autoriza a todos los usuarios
  One := 1; // Valor para activar
  if c_setsockopt(C.Sock, IPPROTO_IP, IP_RECVERR, @One, SizeOf(One)) <> 0 then // Activamos IP_RECVERR: los ICMP de error (TTL excedido) irán a la cola de errores
  begin // Inicio
    c_close(C.Sock); // Si no se pudo, cerramos el socket...
    raise ETraceRouteError.Create('IP_RECVERR no disponible en este sistema'); // ...y avisamos
  end; // Fin
end; // Fin de OpenProbe

procedure CloseProbe(var C: TProbeCtx); // Cierra el socket (Linux / Android)
begin // Inicio
  if C.Sock >= 0 then // Si el socket es válido...
    c_close(C.Sock); // ...lo cerramos
end; // Fin de CloseProbe

function ProbeOnce(var C: TProbeCtx; TTL, Seq, TimeoutMs: Integer; // Envía UNA sonda ICMP Echo (Linux / Android)
  const Token: TTraceCancelToken; // Token de cancelación (puede ser nil)
  out FromAddr: Cardinal; out Reached: Boolean; out Flags: string; // Salidas: quién respondió, si es destino, marcas
  out Rtt: Double): Boolean; // Tiempo medido; el resultado indica si hubo respuesta
var // Variables locales
  Pkt: array[0..39] of Byte; // Paquete ICMP Echo Request a enviar (8 de cabecera + 32 de datos)
  Data: array[0..127] of Byte; // Buffer de datos recibidos (respuesta echo, o cabecera ICMP original cuando es un error)
  Ctrl: array[0..511] of Byte; // Zona de datos auxiliares con el error ICMP
  Dst, Src: TSockAddrIn; // Dirección de destino y dirección del remitente de una respuesta
  SrcLen: Cardinal; // Tamaño de la dirección Src
  Pfd: TPollFD; // Estructura para esperar con poll
  IOV: TIOVec; // Bloque de recepción de datos
  Msg: TMsgHdr; // Mensaje para recvmsg
  SW: TStopwatch; // Cronómetro
  Remain, Slice, PollRes, I: Integer; // Tiempo restante total, tramo de espera, resultado de poll e índice
  N: NativeInt; // Bytes recibidos
  P, PEnd: PByte; // Puntero de recorrido y fin de la zona de control
  Cm: PCMsgHdr; // Mensaje de control actual
  Ee: PSockExtErr; // Descripción del error extendido
  Off: PSockAddrIn; // Dirección del "ofensor": el router que generó el ICMP
  HdrSize: NativeUInt; // Tamaño alineado de la cabecera cmsghdr

  function BE16(O: Integer): Word; // Función local: lee 16 bits big-endian de Data en la posición O
  begin // Inicio
    Result := (Word(Data[O]) shl 8) or Data[O + 1]; // Byte alto desplazado + byte bajo
  end; // Fin de BE16

begin // Inicio
  Result := False; // Por defecto: sin respuesta
  Reached := False; // No es el destino
  Flags := ''; // Sin marcas
  FromAddr := 0; // Sin dirección
  Rtt := -1; // Sin tiempo
  if Cancelled(Token) then Exit; // Si ya está cancelado, ni siquiera enviamos la sonda
  HdrSize := CmsgAlign(SizeOf(TCMsgHdr)); // Calculamos dónde empiezan los datos tras la cabecera cmsg

  SetTTL(C.Sock, TTL); // Fijamos el TTL de esta sonda
  FillChar(Pkt, SizeOf(Pkt), 0); // Paquete a cero (el kernel rellena identificador y checksum en los sockets "ping")
  Pkt[0] := 8; // Tipo 8 = Echo Request (código 0)
  Pkt[6] := Byte(Seq shr 8); Pkt[7] := Byte(Seq and $FF); // Número de secuencia (big-endian) en bytes 6-7: con él reconocemos nuestra sonda
  for I := 8 to High(Pkt) do Pkt[I] := Byte(I); // Datos de relleno: valores crecientes
  Dst := MakeDest(C.Dest, 0); // Destino sin puerto (ICMP no usa puertos)

  SW := TStopwatch.StartNew; // Arrancamos el cronómetro
  if c_sendto(C.Sock, @Pkt, SizeOf(Pkt), 0, @Dst, SizeOf(Dst)) < 0 then // Enviamos el Echo Request
    raise ETraceRouteError.Create('Error al enviar la sonda ICMP'); // Si falla, error

  while True do // Bucle de espera: puede haber respuestas de sondas antiguas que descartar
  begin // Inicio del bucle
    if Cancelled(Token) then Exit; // En cada vuelta comprobamos si se pidió cancelar
    Remain := TimeoutMs - Round(SW.Elapsed.TotalMilliseconds); // Tiempo que queda
    if Remain <= 0 then Exit; // Si se agotó, "sin respuesta"
    Slice := Remain; // Esperaremos como máximo lo que queda...
    if Slice > CancelSliceMs then Slice := CancelSliceMs; // ...pero nunca más de 50 ms seguidos, para poder reaccionar a la cancelación
    Pfd.fd := C.Sock;  Pfd.events := POLLIN or POLLERR;  Pfd.revents := 0; // Vigilamos lectura (Echo Reply) y errores (TTL excedido)
    PollRes := c_poll(Pfd, 1, Slice); // Esperamos solo un tramo corto
    if PollRes < 0 then Exit; // Error de poll: salimos como "sin respuesta"
    if PollRes = 0 then Continue; // Tramo agotado sin eventos: volvemos arriba (comprueba cancelación y tiempo restante)

    if (Pfd.revents and POLLERR) = 0 then // Si el evento NO es un error: puede ser un Echo Reply...
    begin // Inicio
      SrcLen := SizeOf(Src); // Tamaño disponible para la dirección del remitente
      N := c_recvfrom(C.Sock, @Data, SizeOf(Data), MSG_DONTWAIT, @Src, @SrcLen); // Leemos el datagrama (en sockets "ping" llega SIN cabecera IP) y quién lo envió
      if (N >= 8) and (Data[0] = 0) and (BE16(6) = Seq) then // ¿Es un Echo Reply (tipo 0) con NUESTRA secuencia?
      begin // Inicio
        Reached := True; // Respuesta del destino: hemos llegado
        FromAddr := Src.Addr; // Quién respondió
        Rtt := SW.Elapsed.TotalMilliseconds; // Tiempo transcurrido
        Exit(True); // Hubo respuesta
      end; // Fin
      Continue; // Cualquier otro dato se descarta y volvemos a esperar
    end; // Fin

    FillChar(Msg, SizeOf(Msg), 0); // Mensaje a cero
    IOV.Base := @Data;  IOV.Len := SizeOf(Data); // Bloque donde recibir los datos que acompañan al error
    Msg.IOV := @IOV;    Msg.IOVLen := 1; // Un único bloque
    Msg.Control := @Ctrl;  Msg.ControlLen := SizeOf(Ctrl); // Zona para los datos auxiliares (el error ICMP)
    N := c_recvmsg(C.Sock, Msg, MSG_ERRQUEUE or MSG_DONTWAIT); // Leemos de la cola de errores sin bloquear
    if N < 0 then Continue; // Nada que leer: volvemos a esperar

    // Los datos del error son la cabecera ICMP original de nuestra sonda: comprobamos la secuencia (bytes 6-7)
    if (N < 8) or (BE16(6) <> Seq) then Continue; // Si no es de ESTA sonda (error tardío de una anterior), lo descartamos

    P := @Ctrl[0]; // Empezamos por el principio de la zona de control
    PEnd := P + Msg.ControlLen; // Fin de los datos válidos
    while P + SizeOf(TCMsgHdr) <= PEnd do // Recorremos los mensajes de control
    begin // Inicio
      Cm := PCMsgHdr(P); // Mensaje de control actual
      if Cm^.Len < SizeOf(TCMsgHdr) then Break; // Longitud absurda: salimos
      if (Cm^.Level = IPPROTO_IP) and (Cm^.Typ = IP_RECVERR) then // Es el mensaje de error que buscamos
      begin // Inicio
        Ee := PSockExtErr(P + HdrSize); // Los datos del error van tras la cabecera
        Off := PSockAddrIn(PByte(Ee) + SizeOf(TSockExtErr)); // Justo después va la dirección del router que lo originó
        if Ee^.ee_origin = SO_EE_ORIGIN_ICMP then // El error viene de un ICMP remoto
        begin // Inicio
          if (Ee^.ee_type = 11) or (Ee^.ee_type = 3) then // Solo nos interesan TTL excedido (11) e inalcanzable (3); otros (redirecciones, etc.) se ignoran
          begin // Inicio
            FromAddr := Off^.Addr; // Quién envió el ICMP
            Rtt := SW.Elapsed.TotalMilliseconds; // Tiempo transcurrido
            if Ee^.ee_type = 3 then // Tipo 3: Destination Unreachable
            begin // Inicio
              Reached := True; // No hay más camino
              Flags := FlagsFromUnreachCode(Ee^.ee_code); // Marca según el código ICMP (!N, !H, !P...)
            end; // Fin
            Exit(True); // Tipo 11 o 3: hubo respuesta válida
          end; // Fin
        end // Fin de la rama ICMP
        else if Ee^.ee_origin = SO_EE_ORIGIN_LOCAL then // El error se produjo en este equipo
          raise ETraceRouteError.CreateFmt('Error de red local (errno %d)', // Lanzamos excepción con el código de error
            [Ee^.ee_errno]); // Número errno
      end; // Fin
      P := P + CmsgAlign(Cm^.Len); // Pasamos al siguiente mensaje de control (alineado)
    end; // Fin del recorrido
  end; // Fin del bucle de espera
end; // Fin de ProbeOnce (Linux / Android)

{$ENDIF TR_DARWIN} // Fin del bloque macOS vs. Linux/Android
{$ENDIF MSWINDOWS} // Fin del bloque Windows vs. POSIX

{ ------------------------------------------------------------------------ }
{ API publica                                                               }
{ ------------------------------------------------------------------------ }

function TraceRoute(const Host: string; MaxHops, ProbesPerHop, TimeoutMs: Integer; // Implementación de la función pública (los valores por defecto ya están en la interfaz)
  ResolveNames: Boolean; const OnHop: TTraceHopEvent; // DNS inverso y callback por salto
  const Token: TTraceCancelToken): TArray<TTraceHop>; // Token de cancelación; tipo devuelto
var // Variables locales
  C: TProbeCtx; // Contexto de sondeo
  Dest, FromAddr: Cardinal; // IP de destino y dirección de quien respondió
  TTL, P: Integer; // TTL actual y número de sonda dentro del salto
  Seq: Word; // Número de secuencia global de sondas
  Hop: TTraceHop; // Salto que se está construyendo
  Hops: TArray<TTraceHop>; // Lista acumulada de saltos
  Reached, Cancel: Boolean; // Si se llegó al destino y si el usuario canceló desde el callback
  Stop: Boolean; // True si se canceló mediante el token en mitad de un salto
  Fl: string; // Marcas devueltas por la sonda
  Rtt: Double; // Tiempo devuelto por la sonda
  A: Cardinal; // Dirección del salto, para el DNS inverso
begin // Inicio
  Hops := nil; // Lista vacía: así, si se cancela antes del primer salto, se devuelve un array vacío
  if (MaxHops < 1) or (ProbesPerHop < 1) then // Validamos los parámetros
    raise ETraceRouteError.Create('Parametros no validos'); // Error si no tienen sentido
  if Cancelled(Token) then Exit(Hops); // Si ya llegó cancelado, devolvemos vacío sin hacer nada
  if not TryParseIPv4(Host, Dest) then // Si Host no es una IP en formato "a.b.c.d"...
    if not HostByName(Host, Dest) then // ...intentamos resolverlo por DNS (esta llamada no es interrumpible)
      raise ETraceRouteError.CreateFmt('No se pudo resolver "%s"', [Host]); // Si tampoco, error
  if Cancelled(Token) then Exit(Hops); // Si se canceló mientras se resolvía el DNS, salimos sin abrir sockets

  FillChar(C, SizeOf(C), 0); // Contexto a cero
  C.Dest := Dest; // Guardamos el destino
  C.Id := Word(TStopwatch.GetTimeStamp); // Identificador "pseudoaleatorio" basado en el reloj
  OpenProbe(C); // Abrimos manejador / socket según la plataforma
  try // Garantizamos que se liberen los recursos pase lo que pase
    Seq := Word(C.Id); // La secuencia empieza en el identificador
    Cancel := False; // Aún no se ha cancelado desde el callback
    Stop := False; // Aún no se ha cancelado por token
    for TTL := 1 to MaxHops do // Recorremos los saltos: TTL 1, 2, 3...
    begin // Inicio del bucle de saltos
      if Cancelled(Token) then Break; // Antes de empezar cada salto comprobamos la cancelación
      Hop := Default(TTraceHop); // Salto vacío
      Hop.TTL := TTL; // Anotamos su número
      SetLength(Hop.RTT, ProbesPerHop); // Reservamos un RTT por sonda
      for P := 0 to ProbesPerHop - 1 do // Enviamos varias sondas por salto
      begin // Inicio del bucle de sondas
        Inc(Seq); // Nueva secuencia para cada sonda
        if ProbeOnce(C, TTL, Seq, TimeoutMs, Token, FromAddr, Reached, Fl, Rtt) then // Lanzamos la sonda (con el token); True = hubo respuesta
        begin // Inicio
          Hop.RTT[P] := Rtt; // Guardamos el tiempo
          if Hop.Address = '' then // Si aún no tenemos la dirección del salto...
          begin // Inicio
            Hop.Address := AddrToStr(FromAddr); // ...guardamos la del primer router que respondió
            A := FromAddr; // Y la conservamos en binario para el DNS inverso
          end; // Fin
          if Reached then Hop.Reached := True; // Si alguna sonda llegó al destino, marcamos el salto
          if Fl <> '' then Hop.Flags := Fl; // Conservamos las marcas de inalcanzable
        end // Fin de la rama con respuesta
        else // Si no hubo respuesta...
          Hop.RTT[P] := -1; // ...marcamos timeout con -1
        if Cancelled(Token) then // Tras cada sonda comprobamos si nos cancelaron (la sonda pudo salir por ello)
        begin // Inicio
          Stop := True; // Anotamos que hay que abandonar toda la traza
          Break; // Salimos del bucle de sondas
        end; // Fin
      end; // Fin del bucle de sondas
      if Stop then Break; // Salto incompleto por cancelación: lo descartamos y salimos del bucle de saltos

      if ResolveNames and (Hop.Address <> '') then // Si se pidió DNS inverso y hay dirección...
        Hop.HostName := HostByAddr(A); // ...resolvemos el nombre

      Hops := Hops + [Hop]; // Añadimos el salto a la lista
      if Assigned(OnHop) then // Si el usuario dio un callback...
        OnHop(Hop, Cancel); // ...se lo notificamos (puede activar Cancel)
      if Hop.Reached or Cancel then Break; // Paramos si llegamos al destino o se canceló desde el callback
    end; // Fin del bucle de saltos
  finally // Siempre se ejecuta, haya o no excepción
    CloseProbe(C); // Liberamos manejador / socket (en Windows cancela también cualquier petición pendiente)
  end; // Fin del try
  Result := Hops; // Devolvemos todos los saltos completados
end; // Fin de TraceRoute

{$IFDEF MSWINDOWS} // Solo en Windows
initialization // Se ejecuta al cargar la unidad
  GWSAOk := WSAStartup($0202, GWSAData) = 0; // Inicia Winsock 2.2 (necesario para DNS); guarda si tuvo éxito

finalization // Se ejecuta al descargar la unidad
  if GWSAOk then WSACleanup; // Libera Winsock si se había iniciado
{$ENDIF} // Fin del bloque de Windows

end. // Fin de la unidad
