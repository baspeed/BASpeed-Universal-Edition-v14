unit uPingTest; // Nombre de la unidad: debe coincidir con el nombre del fichero (uPingTest.pas)

{
  uPingTest - Test de ping multiplataforma (Windows, Linux, macOS y Android) para Delphi.

  - Ejecuta el comando "ping" del sistema y lo interpreta (independiente del idioma).
  - Admite entre 4 y 30 pings (PING_MIN_COUNT..PING_MAX_COUNT).
  - Se ejecuta en segundo plano con TTask: no bloquea la interfaz.
  - Por CADA ping se dispara OnReply con un TPingReply ya interpretado
    (IP, milisegundos, TTL, bytes, estado, media acumulada, jitter...).
    No se devuelve texto de la salida del comando.
  - Al terminar se dispara OnFinished con un TPingSummary (perdidos, min/media/max...).
  - Los eventos se lanzan en el hilo principal (TThread.Queue): se puede tocar la UI
    directamente. En aplicaciones de consola hay que llamar a CheckSynchronize.
  - Cancel detiene el ping en curso (TerminateProcess en Windows, SIGTERM en POSIX).

  Requisitos: Delphi XE7 o superior (System.Threading).
  Linux: comando "ping" de iputils (paquete iputils-ping); se usa la opcion -O para
         que informe de los pings sin respuesta. BusyBox no la soporta.
  macOS: incluido de serie. Para IPv6 el sistema usa "ping6" (no soportado aqui).
  Android: usa /system/bin/ping, que viene con el sistema. La aplicacion necesita el
         permiso INTERNET (Project > Options > Application > Uses Permissions).
         En Android los pings sin respuesta no se notifican como evento (el ping del
         sistema no ofrece la opcion -O); se reflejan igualmente en Lost del resumen.

  Ejemplo de uso:

    FPing := TPingTester.Create;
    FPing.OnReply := procedure(const R: TPingReply)
      begin
        case R.Status of
          psSuccess:
            Memo1.Lines.Add(Format('#%d  %s  %.1f ms  TTL=%d  %d bytes  (media %.1f ms)',
              [R.Index, R.IP, R.TimeMs, R.TTL, R.Bytes, R.AvgMs]));
          psTimeout:
            Memo1.Lines.Add(Format('#%d  %s  sin respuesta', [R.Index, R.IP]));
          psUnreachable:
            Memo1.Lines.Add(Format('#%d  %s  destino inaccesible', [R.Index, R.IP]));
        end;
      end;
    FPing.OnFinished := procedure(const S: TPingSummary)
      begin
        Memo1.Lines.Add(Format('Recibidos %d/%d - Perdidos %.0f%% - min/media/max %.1f/%.1f/%.1f ms',
          [S.Received, S.Requested, S.LossPercent, S.MinMs, S.AvgMs, S.MaxMs]));
      end;
    FPing.Start('8.8.8.8', 10);

    Unidad creada por Jos  Ignacio Legido (djnacho de bandaancha.eu) con ayuda de la IA Claude (de Antrophic)
    Deputada y optimizada por Jos  Ignacio Legido (djnacho de bandaancha.eu) con la ayuda de la IA Claude (de Antrophic) y Delphi 13 Florence
}

{$IF DEFINED(LINUX) OR DEFINED(MACOS) OR DEFINED(ANDROID)} // Si la plataforma es de tipo POSIX (Linux, macOS o Android)...
  {$DEFINE PING_POSIX} // ...define el simbolo PING_POSIX, que agrupa el codigo comun a las tres
{$ENDIF} // Fin de la definicion del simbolo PING_POSIX

interface // Seccion publica: lo que ven las demas unidades que usen esta unidad

uses
  System.SysUtils, System.Classes, System.Threading, System.SyncObjs; // SysUtils: excepciones y cadenas; Classes: TBytes y otros; Threading: TTask/ITask; SyncObjs: TCriticalSection

const
  PING_MIN_COUNT = 4;  // Numero minimo de pings permitido por Start
  PING_MAX_COUNT = 30; // Numero maximo de pings permitido por Start

type
  EPingError = class(Exception); // Excepcion propia de la unidad (host no valido, test ya en ejecucion...)

  TPingStatus = ( // Resultado posible de un ping individual
    psSuccess,      // respuesta correcta
    psTimeout,      // sin respuesta (tiempo de espera agotado)
    psUnreachable   // un router/host respondio con error (destino inaccesible, etc.)
  );

  { Resultado de UN ping. }
  TPingReply = record // Registro que se entrega al evento OnReply por cada ping
    Index: Integer;       // numero de ping (1..n), en orden de llegada
    Status: TPingStatus;  // estado del ping (correcto, timeout o inaccesible)
    Host: string;         // host indicado por el usuario (nombre o IP)
    IP: string;           // IP que respondio (o IP de destino si no hubo respuesta)
    TimeMs: Double;       // tiempo de ida y vuelta en ms (0 si no hubo respuesta; "<1 ms" = 1)
    TTL: Integer;         // TTL / hop limit (0 si no hubo respuesta)
    Bytes: Integer;       // tamano de la respuesta en bytes (0 si no hubo respuesta)
    AvgMs: Double;        // media acumulada de las respuestas correctas hasta ahora
    JitterMs: Double;     // variacion respecto a la respuesta correcta anterior
    Timestamp: TDateTime; // momento en que se recibio el resultado
    Message: string;      // texto del sistema si Status <> psSuccess (puede estar localizado)
  end;

  { Resumen final del test. }
  TPingSummary = record // Registro que se entrega al evento OnFinished al terminar el test
    Host: string;         // host indicado por el usuario
    TargetIP: string;     // IP resuelta del destino (vacia si no se pudo resolver)
    Requested: Integer;   // numero de pings solicitados
    Received: Integer;    // numero de pings con respuesta correcta
    Lost: Integer;        // numero de pings perdidos (solicitados - recibidos)
    LossPercent: Double;  // porcentaje de pings perdidos
    MinMs, AvgMs, MaxMs: Double; // tiempo minimo, medio y maximo de las respuestas correctas
    JitterMs: Double;     // jitter medio (variacion media entre pings consecutivos)
    Cancelled: Boolean;   // True si el usuario cancelo el test
    ErrorMsg: string;     // no vacio si no se pudo hacer el ping (host desconocido, etc.)
  end;

  TPingReplyEvent    = reference to procedure(const AReply: TPingReply);      // Tipo del evento por cada ping (admite metodos y procedimientos anonimos)
  TPingFinishedEvent = reference to procedure(const ASummary: TPingSummary);  // Tipo del evento de fin de test

  TLineProc = reference to procedure(const ALine: string); // Procedimiento que recibe cada linea de texto que produce el comando ping (uso interno)

  TPingTester = class // Clase principal: lanza y controla un test de ping
  private
    FLock: TCriticalSection;        // Seccion critica que protege los campos compartidos entre hilos
    FTask: ITask;                   // Tarea en segundo plano que ejecuta el ping
    FRunning: Boolean;              // True mientras haya un test en marcha
    FCancelRequested: Boolean;      // True si se ha pedido cancelar el test
    FProcess: NativeUInt;           // Windows: handle del proceso
    FPid: Integer;                  // POSIX (Linux, macOS, Android): pid del proceso ping
    FOnReply: TPingReplyEvent;      // Manejador del evento OnReply
    FOnFinished: TPingFinishedEvent;// Manejador del evento OnFinished
    function IsCancelRequested: Boolean; // Lee (de forma segura entre hilos) si se pidio cancelar
    function GetIsRunning: Boolean;      // Lectura de la propiedad IsRunning
    procedure RunPingProcess(const AHost: string; ACount: Integer;
      const AOnLine: TLineProc); // Ejecuta el comando ping del sistema y entrega cada linea de salida a AOnLine
    procedure Execute(AHost: string; ACount: Integer;
      AOnReply: TPingReplyEvent; AOnFinished: TPingFinishedEvent); // Cuerpo de la tarea: lanza el ping, interpreta la salida y notifica
  public
    constructor Create; // Constructor
    destructor Destroy; override; // Destructor: cancela y espera a que termine la tarea

    { Lanza el test en segundo plano. ACount debe estar entre 4 y 30. }
    procedure Start(const AHost: string; ACount: Integer = 4);
    { Solicita la cancelacion del test en curso (no bloquea). }
    procedure Cancel;

    property IsRunning: Boolean read GetIsRunning; // Indica si hay un test en curso (solo lectura)
    property OnReply: TPingReplyEvent read FOnReply write FOnReply; // Evento que se dispara por cada ping
    property OnFinished: TPingFinishedEvent read FOnFinished write FOnFinished; // Evento que se dispara al acabar el test
  end;

{ Comprueba que el host sea un nombre DNS / IP razonable (evita inyeccion de comandos). }
function IsValidPingHost(const AHost: string): Boolean;

implementation // Seccion privada: implementacion de lo declarado arriba

uses
  System.RegularExpressions // Expresiones regulares (TRegEx, TMatch) para interpretar la salida de ping
  {$IFDEF MSWINDOWS}, Winapi.Windows{$ENDIF} // Solo en Windows: API de Windows (pipes, procesos...)
  {$IFDEF PING_POSIX}, Posix.Base, Posix.Signal{$ENDIF}; // Solo en Linux/macOS/Android: libc y senales (kill, SIGTERM)

{$IF NOT (DEFINED(MSWINDOWS) OR DEFINED(PING_POSIX))} // Si la plataforma no es ninguna de las soportadas...
  {$MESSAGE ERROR 'uPingTest solo soporta Windows, Linux, macOS y Android'} // ...detiene la compilacion con este error
{$ENDIF} // Fin de la comprobacion de plataforma

{$IFDEF PING_POSIX} // Declaraciones de funciones de la libc, solo en Linux/macOS/Android
function c_popen(command, mode: MarshaledAString): Pointer; cdecl; // popen: ejecuta un comando y abre una tuberia para leer su salida
  external libc name _PU + 'popen'; // Enlaza con la funcion "popen" de la libc
function c_pclose(stream: Pointer): Integer; cdecl; // pclose: cierra la tuberia y espera a que termine el comando
  external libc name _PU + 'pclose'; // Enlaza con la funcion "pclose" de la libc
function c_fgets(buffer: Pointer; size: Integer; stream: Pointer): Pointer; cdecl; // fgets: lee una linea (o un trozo) de la tuberia
  external libc name _PU + 'fgets'; // Enlaza con la funcion "fgets" de la libc
{$ENDIF} // Fin de las declaraciones de libc

{ ---------------------------- Utilidades ---------------------------- }

function IsValidPingHost(const AHost: string): Boolean; // Valida el host para evitar inyeccion de comandos en el shell
var
  C: Char; // Caracter que se esta examinando
begin
  Result := False; // Por defecto el host se considera no valido
  if (AHost = '') or (Length(AHost) > 253) or (AHost[1] = '-') then // Vacio, demasiado largo (maximo DNS) o empieza por '-' (parece una opcion)
    Exit; // Sale con False
  for C in AHost do // Recorre cada caracter del host
    if not CharInSet(C, ['a'..'z', 'A'..'Z', '0'..'9', '.', '-', '_', ':']) then // Solo se permiten letras, digitos y . - _ :
      Exit; // Cualquier otro caracter invalida el host
  Result := True; // Si todos los caracteres son validos, el host es valido
end; // Fin de IsValidPingHost

{ Extrae la primera direccion IPv4 (o, si no hay, IPv6) de un texto. }
function ExtractIP(const S: string): string; // Devuelve la IP encontrada en S, o '' si no hay ninguna
var
  M: TMatch; // Resultado de la busqueda con expresion regular
begin
  M := TRegEx.Match(S, '\b(\d{1,3}(?:\.\d{1,3}){3})\b'); // Busca un patron IPv4: cuatro grupos de 1 a 3 digitos separados por puntos
  if M.Success then // Si se encontro una IPv4...
    Exit(M.Groups[1].Value); // ...la devuelve
  M := TRegEx.Match(S, '[0-9a-fA-F]{0,4}(?::[0-9a-fA-F]{0,4}){2,7}'); // Si no, busca un patron IPv6: grupos hexadecimales separados por ':'
  if M.Success then // Si se encontro una IPv6...
    Result := M.Value // ...la devuelve
  else // Si no se encontro nada...
    Result := ''; // ...devuelve cadena vacia
end; // Fin de ExtractIP

{ ------------------------- Interprete de la salida ------------------------- }

type
  { Convierte las lineas de salida de ping (en cualquier idioma) en TPingReply.
    Se usa solo desde el hilo de la tarea. }
  TPingParser = class // Clase interna que interpreta linea a linea la salida del comando ping
  private
    SeenHeader: Boolean;   // True cuando ya se leyo la cabecera ("Pinging..." / "PING ...")
    StatsStarted: Boolean; // True cuando empieza el bloque de estadisticas finales (se ignora)
    HasPrev: Boolean;      // True si ya hubo una respuesta correcta anterior (para el jitter)
    PrevMs: Double;        // Tiempo de la respuesta correcta anterior
    SumMs, JitterSum: Double; // Suma de tiempos y suma de jitters (para calcular medias)
    JitterCount: Integer;  // Cantidad de valores de jitter acumulados
  public
    Host: string;        // Host solicitado por el usuario
    TargetIP: string;    // IP de destino leida de la cabecera
    ErrorLine: string;   // primera linea "rara" (host desconocido, ping no encontrado...)
    Events: Integer;     // pings notificados (con o sin respuesta)
    Received: Integer;   // pings con respuesta correcta
    MinMs, MaxMs: Double; // Tiempo minimo y maximo observados
    constructor Create(const AHost: string); // Constructor: recibe el host
    { True si la linea corresponde a un ping y rellena AReply. }
    function Feed(const ALine: string; out AReply: TPingReply): Boolean; // Procesa una linea de salida
    procedure FillSummary(var ASummary: TPingSummary); // Vuelca las estadisticas acumuladas en el resumen
  end; // Fin de TPingParser

constructor TPingParser.Create(const AHost: string); // Implementacion del constructor del interprete
begin
  inherited Create; // Llama al constructor de TObject
  Host := AHost; // Guarda el host
end; // Fin del constructor

function TPingParser.Feed(const ALine: string; out AReply: TPingReply): Boolean; // Interpreta una linea de salida
var
  Line, Low, IP: string; // Linea sin espacios, la misma en minusculas, y una IP extraida
  M: TMatch;             // Resultado de las expresiones regulares
  HasTTL, IsSuccess: Boolean; // Si la linea contiene TTL y si es una respuesta correcta
  T, J: Double;          // Tiempo de la respuesta y jitter calculado
begin
  Result := False; // Por defecto: la linea no es un ping
  AReply := Default(TPingReply); // Inicializa la respuesta a ceros / vacios
  Line := Trim(ALine); // Quita espacios y retornos de carro de los extremos

  if Line = '' then // Si la linea esta vacia...
  begin
    {$IFDEF MSWINDOWS} // Solo en Windows:
    // En Windows una linea vacia tras la cabecera marca el inicio de las estadisticas
    if SeenHeader then // Si ya se leyo la cabecera...
      StatsStarted := True; // ...a partir de aqui son estadisticas
    {$ENDIF} // Fin del codigo exclusivo de Windows
    Exit; // Una linea vacia nunca es un ping
  end; // Fin del tratamiento de linea vacia
  Low := LowerCase(Line); // Version en minusculas para comparar sin distinguir mayusculas

  {$IFDEF MSWINDOWS} // Interpretacion de la cabecera y estadisticas en Windows
  // La primera linea no vacia es la cabecera: "Pinging host [ip] with 32 bytes..."
  if not SeenHeader then // Si todavia no se leyo la cabecera...
  begin
    SeenHeader := True; // ...esta linea es la cabecera
    TargetIP := ExtractIP(Line); // Guarda la IP de destino que aparece en ella
    if TargetIP = '' then       // p.ej. host no encontrado
      ErrorLine := Line; // Sin IP, la "cabecera" es en realidad un mensaje de error
    Exit; // La cabecera no es un ping
  end; // Fin del tratamiento de cabecera
  if StatsStarted then // Si ya empezaron las estadisticas finales...
    Exit; // ...se ignoran
  {$ELSE} // Interpretacion de la cabecera y estadisticas en Linux/macOS/Android
  if Low.StartsWith('---') then // La linea "--- host ping statistics ---" abre las estadisticas
    StatsStarted := True; // Marca el inicio de las estadisticas
  if StatsStarted then // Si ya estamos en las estadisticas...
    Exit; // ...se ignora la linea
  if Low.StartsWith('ping ') then   // cabecera: "PING host (ip) 56(84) bytes of data."
  begin
    SeenHeader := True; // Se ha leido la cabecera
    TargetIP := ExtractIP(Line); // Guarda la IP de destino
    Exit; // La cabecera no es un ping
  end; // Fin del tratamiento de cabecera
  {$ENDIF} // Fin de la separacion por plataforma

  HasTTL := (Pos('ttl=', Low) > 0) or (Pos('hlim=', Low) > 0); // Una respuesta correcta contiene "ttl=" (IPv4) o "hlim=" (IPv6 en macOS)
  M := TRegEx.Match(Low, '[=<]\s*(\d+(?:[.,]\d+)?)\s*ms'); // Busca el tiempo: "=12ms", "<1ms" o "=12.3 ms" (con punto o coma decimal)
  IsSuccess := HasTTL and M.Success; // Es correcta si hay TTL y tiempo

  if not IsSuccess then // Si no es una respuesta correcta...
  begin
    {$IFDEF MSWINDOWS} // En Windows...
    // Dentro del bloque de Windows, toda linea es el resultado de un ping
    {$ELSE} // En Linux/macOS/Android...
    // En Linux/macOS/Android las lineas de ping llevan "icmp_seq"
    if Pos('icmp_seq', Low) = 0 then // Si no contiene "icmp_seq", no es una linea de ping...
    begin
      if ErrorLine = '' then // ...se guarda la primera como posible mensaje de error
        ErrorLine := Line; // Guarda la linea de error
      Exit; // No es un ping
    end; // Fin de la comprobacion de icmp_seq
    {$ENDIF} // Fin de la separacion por plataforma
  end; // Fin de la comprobacion de respuesta no correcta

  Inc(Events); // Cuenta un ping mas (con o sin respuesta)
  AReply.Index := Events; // Numero de orden del ping
  AReply.Host := Host; // Host solicitado
  AReply.Timestamp := Now; // Momento actual

  if IsSuccess then // Respuesta correcta
  begin
    AReply.Status := psSuccess; // Estado: correcto
    T := StrToFloatDef(StringReplace(M.Groups[1].Value, ',', '.', []), 0,
      TFormatSettings.Invariant); // Convierte el tiempo a numero (cambia coma por punto y usa formato invariante)
    AReply.TimeMs := T; // Guarda el tiempo en ms

    IP := ExtractIP(Line); // Intenta leer la IP que respondio
    if IP = '' then // Si la linea no trae IP...
      IP := TargetIP; // ...usa la IP de destino de la cabecera
    AReply.IP := IP; // Guarda la IP

    M := TRegEx.Match(Low, '(?:ttl|hlim)=(\d+)'); // Busca el valor del TTL
    if M.Success then // Si se encontro...
      AReply.TTL := StrToIntDef(M.Groups[1].Value, 0); // ...lo guarda

    M := TRegEx.Match(Low, 'bytes[=:]\s*(\d+)'); // Formato Windows: "bytes=32"
    if not M.Success then // Si no coincide...
      M := TRegEx.Match(Low, '(\d+)\s*bytes'); // ...formato Linux/macOS/Android: "64 bytes from..."
    if M.Success then // Si se encontro el tamano...
      AReply.Bytes := StrToIntDef(M.Groups[1].Value, 0); // ...lo guarda

    // Estadisticas acumuladas
    if Received = 0 then // Si es la primera respuesta correcta...
    begin
      MinMs := T; // ...es a la vez el minimo...
      MaxMs := T; // ...y el maximo
    end
    else // Si ya hubo respuestas anteriores...
    begin
      if T < MinMs then MinMs := T; // Actualiza el minimo si procede
      if T > MaxMs then MaxMs := T; // Actualiza el maximo si procede
    end; // Fin de la actualizacion de min/max
    Inc(Received); // Una respuesta correcta mas
    SumMs := SumMs + T; // Acumula el tiempo para la media
    if HasPrev then // Si hubo una respuesta correcta anterior...
    begin
      J := Abs(T - PrevMs); // ...el jitter es la diferencia absoluta con ella
      JitterSum := JitterSum + J; // Acumula el jitter
      Inc(JitterCount); // Cuenta un valor de jitter mas
      AReply.JitterMs := J; // Guarda el jitter de este ping
    end; // Fin del calculo de jitter
    PrevMs := T; // Recuerda este tiempo para el siguiente ping
    HasPrev := True; // A partir de ahora hay un ping anterior
    AReply.AvgMs := SumMs / Received; // Media acumulada hasta este ping
  end // Fin del caso de respuesta correcta
  else // Ping sin respuesta correcta
  begin
    // Sin respuesta: si la linea menciona una IP, alguien contesto con un error
    IP := ExtractIP(Line); // Busca una IP en la linea
    if IP <> '' then // Si hay IP...
    begin
      AReply.Status := psUnreachable; // ...un equipo respondio con error (destino inaccesible, etc.)
      AReply.IP := IP; // IP del equipo que respondio
    end
    else // Si no hay IP...
    begin
      AReply.Status := psTimeout; // ...no hubo respuesta: tiempo agotado
      AReply.IP := TargetIP; // Se informa de la IP de destino
    end; // Fin de la clasificacion del fallo
    AReply.Message := Line; // Conserva el texto original del sistema como mensaje
    if Received > 0 then // Si ya hay respuestas correctas...
      AReply.AvgMs := SumMs / Received; // ...informa tambien de la media acumulada
  end; // Fin del caso sin respuesta

  Result := True; // La linea era un ping y AReply esta rellena
end; // Fin de Feed

procedure TPingParser.FillSummary(var ASummary: TPingSummary); // Copia las estadisticas acumuladas al resumen final
begin
  ASummary.TargetIP := TargetIP; // IP de destino
  ASummary.Received := Received; // Respuestas correctas
  if Received > 0 then // Si hubo alguna respuesta correcta...
  begin
    ASummary.MinMs := MinMs; // ...tiempo minimo
    ASummary.MaxMs := MaxMs; // ...tiempo maximo
    ASummary.AvgMs := SumMs / Received; // ...tiempo medio
  end; // Fin del bloque de estadisticas de tiempo
  if JitterCount > 0 then // Si hay datos de jitter...
    ASummary.JitterMs := JitterSum / JitterCount; // ...jitter medio
end; // Fin de FillSummary

{ ---------------------------- TPingTester ---------------------------- }

constructor TPingTester.Create; // Constructor de la clase principal
begin
  inherited Create; // Llama al constructor de TObject
  FLock := TCriticalSection.Create; // Crea la seccion critica para proteger los campos compartidos
end; // Fin del constructor

destructor TPingTester.Destroy; // Destructor de la clase principal
begin
  Cancel; // Pide cancelar cualquier ping en curso
  if FTask <> nil then // Si hay una tarea lanzada...
    FTask.Wait; // ...espera a que termine antes de liberar nada
  FLock.Free; // Libera la seccion critica
  inherited; // Llama al destructor de TObject
end; // Fin del destructor

function TPingTester.IsCancelRequested: Boolean; // Lectura segura de FCancelRequested
begin
  FLock.Enter; // Entra en la seccion critica
  try
    Result := FCancelRequested; // Lee el valor
  finally
    FLock.Leave; // Sale de la seccion critica siempre, aunque haya error
  end;
end; // Fin de IsCancelRequested

function TPingTester.GetIsRunning: Boolean; // Lectura segura de FRunning
begin
  FLock.Enter; // Entra en la seccion critica
  try
    Result := FRunning; // Lee el valor
  finally
    FLock.Leave; // Sale de la seccion critica
  end;
end; // Fin de GetIsRunning

procedure TPingTester.Cancel; // Cancela el test en curso
begin
  FLock.Enter; // Entra en la seccion critica
  try
    FCancelRequested := True; // Marca que se pidio cancelar
    {$IFDEF MSWINDOWS} // En Windows...
    if FProcess <> 0 then // ...si el proceso ping esta en marcha...
      TerminateProcess(FProcess, 1); // ...lo termina a la fuerza
    {$ELSE} // En Linux/macOS/Android...
    if FPid > 0 then // ...si se conoce el pid del proceso ping...
      kill(FPid, SIGTERM); // ...le envia la senal de terminacion
    {$ENDIF} // Fin de la separacion por plataforma
  finally
    FLock.Leave; // Sale de la seccion critica
  end;
end; // Fin de Cancel

procedure TPingTester.Start(const AHost: string; ACount: Integer); // Inicia el test en segundo plano
var
  LHost: string; // Host ya limpio de espacios
  LReply: TPingReplyEvent; // Copia local del manejador OnReply
  LFinished: TPingFinishedEvent; // Copia local del manejador OnFinished
begin
  if (ACount < PING_MIN_COUNT) or (ACount > PING_MAX_COUNT) then // Si el numero de pings esta fuera de rango...
    raise EArgumentOutOfRangeException.CreateFmt(
      'El numero de pings debe estar entre %d y %d', [PING_MIN_COUNT, PING_MAX_COUNT]); // ...lanza una excepcion con el rango permitido

  LHost := Trim(AHost); // Quita espacios al principio y al final del host
  if not IsValidPingHost(LHost) then // Si el host no es valido...
    raise EPingError.Create('Nombre de host o direccion IP no valido'); // ...lanza una excepcion

  FLock.Enter; // Entra en la seccion critica
  try
    if FRunning then // Si ya hay un test en marcha...
      raise EPingError.Create('Ya hay un test de ping en ejecucion'); // ...no se permite lanzar otro
    FRunning := True; // Marca el test como en marcha
    FCancelRequested := False; // Borra cualquier cancelacion anterior
    FProcess := 0; // Reinicia el handle del proceso (Windows)
    FPid := 0; // Reinicia el pid del proceso (POSIX)
  finally
    FLock.Leave; // Sale de la seccion critica
  end;

  // Copias locales: los eventos en cola no dependen de Self
  LReply := FOnReply; // Copia el manejador OnReply
  LFinished := FOnFinished; // Copia el manejador OnFinished

  FTask := TTask.Run( // Lanza la tarea en un hilo del pool de hilos
    procedure // Procedimiento anonimo que se ejecuta en segundo plano
    begin
      Execute(LHost, ACount, LReply, LFinished); // Ejecuta el test de ping
    end); // Fin del procedimiento anonimo
end; // Fin de Start

procedure TPingTester.Execute(AHost: string; ACount: Integer;
  AOnReply: TPingReplyEvent; AOnFinished: TPingFinishedEvent); // Cuerpo de la tarea (se ejecuta en el hilo secundario)
var
  Summary: TPingSummary; // Resumen que se enviara al terminar
  Parser: TPingParser;   // Interprete de la salida de ping
begin
  Summary := Default(TPingSummary); // Inicializa el resumen a ceros / vacios
  Summary.Host := AHost; // Host solicitado
  Summary.Requested := ACount; // Pings solicitados
  Parser := TPingParser.Create(AHost); // Crea el interprete de salida
  try
    try
      RunPingProcess(AHost, ACount, // Ejecuta el comando ping y recibe cada linea de salida...
        procedure(const ALine: string) // ...en este procedimiento anonimo
        var
          Reply: TPingReply; // Respuesta interpretada
        begin
          if Parser.Feed(ALine, Reply) and Assigned(AOnReply) then // Si la linea es un ping y hay manejador...
            TThread.Queue(nil, // ...encola la llamada para que se ejecute en el hilo principal
              procedure // Procedimiento anonimo que se ejecutara en el hilo principal
              begin
                AOnReply(Reply); // Notifica el ping al usuario
              end); // Fin del procedimiento encolado
        end); // Fin del procedimiento que recibe las lineas
    except
      on E: Exception do // Si algo falla al lanzar o leer el proceso...
        Summary.ErrorMsg := E.Message; // ...guarda el mensaje de error en el resumen
    end; // Fin del bloque de excepciones

    Summary.Cancelled := IsCancelRequested; // Indica si el test fue cancelado
    Parser.FillSummary(Summary); // Copia las estadisticas al resumen

    // Sin ningun ping interpretado: host desconocido, ping no instalado, etc.
    if (not Summary.Cancelled) and (Summary.ErrorMsg = '') and
       (Parser.Events = 0) and (Parser.ErrorLine <> '') then // Si no hubo cancelacion, ni error previo, ni ningun ping, pero si una linea de error...
      Summary.ErrorMsg := Parser.ErrorLine; // ...esa linea es el motivo del fallo

    if (not Summary.Cancelled) and (Summary.ErrorMsg = '') then // Si el test termino con normalidad...
    begin
      Summary.Lost := ACount - Summary.Received; // ...los perdidos son los solicitados menos los recibidos
      if Summary.Lost < 0 then // Proteccion por si se recibieron mas de los esperados
        Summary.Lost := 0; // Nunca negativo
      Summary.LossPercent := Summary.Lost * 100 / ACount; // Porcentaje de perdida
    end; // Fin del calculo de perdidos
  finally
    Parser.Free; // Libera el interprete
    FLock.Enter; // Entra en la seccion critica
    try
      FRunning := False; // Marca que el test ya no esta en marcha
    finally
      FLock.Leave; // Sale de la seccion critica
    end;
  end; // Fin del bloque protegido

  if Assigned(AOnFinished) then // Si hay manejador de fin de test...
    TThread.Queue(nil, // ...encola la llamada al hilo principal
      procedure // Procedimiento anonimo que se ejecutara en el hilo principal
      begin
        AOnFinished(Summary); // Entrega el resumen al usuario
      end); // Fin del procedimiento encolado
end; // Fin de Execute

{ ------------------- Ejecucion del proceso: Windows ------------------- }

{$IFDEF MSWINDOWS} // Codigo exclusivo de Windows
procedure TPingTester.RunPingProcess(const AHost: string; ACount: Integer;
  const AOnLine: TLineProc); // Lanza ping.exe, lee su salida por una tuberia y la entrega linea a linea
var
  Sa: TSecurityAttributes;       // Atributos de seguridad de la tuberia (heredable por el proceso hijo)
  RdPipe, WrPipe: THandle;       // Extremos de lectura y escritura de la tuberia
  StartInfo: TStartupInfo;       // Configuracion de arranque del proceso
  ProcInfo: TProcessInformation; // Informacion del proceso creado
  CmdLine: string;               // Linea de comandos completa
  Buf: array[0..4095] of Byte;   // Buffer de lectura de la tuberia
  Pending: TBytes;               // Bytes leidos que aun no forman una linea completa
  BytesRead: DWORD;              // Bytes leidos en la ultima lectura
  OldLen: Integer;               // Longitud previa de Pending al anadir datos
  Enc: TEncoding;                // Codificacion con la que ping.exe escribe su salida

  procedure EmitLines(AFinal: Boolean); // Extrae de Pending las lineas completas y las entrega
  var
    I, First: Integer; // Indice de recorrido y posicion de inicio de la linea actual
  begin
    First := 0; // La primera linea empieza en el byte 0
    for I := 0 to High(Pending) do // Recorre todos los bytes pendientes
      if Pending[I] = 10 then // Si es un salto de linea (LF)...
      begin
        AOnLine(TrimRight(Enc.GetString(Pending, First, I - First))); // ...decodifica la linea y la entrega sin el CR final
        First := I + 1; // La siguiente linea empieza despues del salto
      end; // Fin del tratamiento del salto de linea
    if AFinal and (First < Length(Pending)) then // Si es la ultima pasada y queda texto sin salto de linea...
      AOnLine(TrimRight(Enc.GetString(Pending, First, Length(Pending) - First))); // ...tambien se entrega
    Pending := Copy(Pending, First, Length(Pending) - First); // Conserva solo los bytes de la linea incompleta
  end; // Fin de EmitLines

begin
  // -n: numero de peticiones, -w: timeout por respuesta en ms
  CmdLine := Format('ping -n %d -w 2000 %s', [ACount, AHost]); // Construye el comando: numero de pings y timeout de 2 s
  UniqueString(CmdLine); // CreateProcess necesita un buffer modificable: asegura que la cadena es unica

  Sa.nLength := SizeOf(Sa); // Tamano de la estructura
  Sa.bInheritHandle := True; // Los handles de la tuberia seran heredables por el proceso hijo
  Sa.lpSecurityDescriptor := nil; // Seguridad por defecto
  if not CreatePipe(RdPipe, WrPipe, @Sa, 0) then // Crea la tuberia; si falla...
    RaiseLastOSError; // ...lanza la excepcion con el ultimo error del sistema
  try
    SetHandleInformation(RdPipe, HANDLE_FLAG_INHERIT, 0); // El extremo de lectura no debe heredarlo el hijo

    FillChar(StartInfo, SizeOf(StartInfo), 0); // Pone a cero la estructura de arranque
    StartInfo.cb := SizeOf(StartInfo); // Tamano de la estructura
    StartInfo.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW; // Usaremos handles estandar redirigidos y control de ventana
    StartInfo.wShowWindow := SW_HIDE; // Ventana oculta
    StartInfo.hStdInput := GetStdHandle(STD_INPUT_HANDLE); // Entrada estandar: la del proceso actual
    StartInfo.hStdOutput := WrPipe; // Salida estandar: extremo de escritura de la tuberia
    StartInfo.hStdError := WrPipe; // Salida de error: tambien la tuberia
    FillChar(ProcInfo, SizeOf(ProcInfo), 0); // Pone a cero la informacion del proceso

    if not CreateProcess(nil, PChar(CmdLine), nil, nil, True,
      CREATE_NO_WINDOW, nil, nil, StartInfo, ProcInfo) then // Crea el proceso ping sin ventana y heredando handles; si falla...
      RaiseLastOSError; // ...lanza la excepcion con el error del sistema

    // El extremo de escritura solo debe seguir abierto en el proceso hijo
    CloseHandle(WrPipe); // Cierra nuestra copia del extremo de escritura (asi ReadFile termina cuando ping acaba)
    WrPipe := 0; // Marca el handle como ya cerrado

    FLock.Enter; // Entra en la seccion critica
    try
      FProcess := ProcInfo.hProcess; // Guarda el handle para que Cancel pueda terminar el proceso
      if FCancelRequested then // Si se cancelo mientras se creaba el proceso...
        TerminateProcess(ProcInfo.hProcess, 1); // ...lo termina inmediatamente
    finally
      FLock.Leave; // Sale de la seccion critica
    end;

    Enc := nil; // Inicializa a nil para que Free sea seguro en el finally
    try
      // ping.exe escribe en la pagina de codigos OEM de la consola
      Enc := TEncoding.GetEncoding(GetOEMCP); // Obtiene la codificacion OEM del sistema
      while ReadFile(RdPipe, Buf, SizeOf(Buf), BytesRead, nil) and (BytesRead > 0) do // Lee de la tuberia mientras haya datos
      begin
        OldLen := Length(Pending); // Longitud actual de los bytes pendientes
        SetLength(Pending, OldLen + Integer(BytesRead)); // Amplia el buffer pendiente
        Move(Buf[0], Pending[OldLen], BytesRead); // Copia los bytes recien leidos al final
        EmitLines(False); // Entrega las lineas completas que haya
      end; // Fin del bucle de lectura
      EmitLines(True); // Entrega lo que quede, aunque no termine en salto de linea
      WaitForSingleObject(ProcInfo.hProcess, INFINITE); // Espera a que el proceso termine del todo
    finally
      Enc.Free; // Libera la codificacion
      FLock.Enter; // Entra en la seccion critica
      try
        FProcess := 0; // Ya no hay proceso que cancelar (evita usar un handle cerrado)
      finally
        FLock.Leave; // Sale de la seccion critica
      end;
      CloseHandle(ProcInfo.hThread); // Cierra el handle del hilo principal del proceso
      CloseHandle(ProcInfo.hProcess); // Cierra el handle del proceso
    end;
  finally
    if WrPipe <> 0 then // Si el extremo de escritura no llego a cerrarse (error al crear el proceso)...
      CloseHandle(WrPipe); // ...lo cierra
    CloseHandle(RdPipe); // Cierra el extremo de lectura
  end;
end; // Fin de RunPingProcess (Windows)
{$ENDIF MSWINDOWS} // Fin del codigo exclusivo de Windows

{ ------------------ Ejecucion del proceso: Linux / macOS / Android ------------------ }

{$IFDEF PING_POSIX} // Codigo comun a Linux, macOS y Android
procedure TPingTester.RunPingProcess(const AHost: string; ACount: Integer;
  const AOnLine: TLineProc); // Lanza ping mediante popen, lee su salida y la entrega linea a linea
var
  Cmd, Mode: UTF8String;          // Comando a ejecutar y modo de apertura ('r' = lectura)
  Stream: Pointer;                // Tuberia devuelta por popen
  Buf: array[0..1023] of AnsiChar;// Buffer de lectura para fgets
  Acc, Chunk: string;             // Acumulador de la linea actual y trozo recien leido
  GotPid, DoKill: Boolean;        // Si ya se leyo el pid y si hay que matar el proceso por cancelacion
  Pid: Integer;                   // Pid del proceso ping

  procedure HandleLine(const ALine: string); // Trata cada linea completa recibida
  begin
    if not GotPid then // La primera linea recibida es el pid...
    begin
      // La primera linea es el pid (echo $$) y no forma parte de la salida de ping
      GotPid := True; // Ya se ha leido el pid
      Pid := StrToIntDef(Trim(ALine), 0); // Convierte la linea a numero
      FLock.Enter; // Entra en la seccion critica
      try
        FPid := Pid; // Guarda el pid para que Cancel pueda usarlo
        DoKill := FCancelRequested and (Pid > 0); // Si ya se habia pedido cancelar, hay que matar el proceso
      finally
        FLock.Leave; // Sale de la seccion critica
      end;
      if DoKill then // Si se cancelo antes de conocer el pid...
        kill(Pid, SIGTERM); // ...envia ahora la senal de terminacion
    end // Fin del tratamiento de la linea del pid
    else // Las demas lineas son salida de ping...
      AOnLine(ALine); // ...se entregan al interprete
  end; // Fin de HandleLine

begin
  GotPid := False; // Al empezar todavia no se ha leido el pid
  // "echo $$; exec ping ..." -> el pid del shell pasa a ser el de ping, lo que
  // permite cancelar enviando SIGTERM.
  //   Linux (iputils): -W = timeout en segundos; -O = informar de pings sin respuesta
  //   Android:         ping del sistema (/system/bin/ping); -W = timeout en segundos, sin -O
  //   macOS (BSD):     -W = timeout en milisegundos (informa de los timeouts por defecto)
  {$IF DEFINED(LINUX)} // Comando para Linux
  Cmd := UTF8String(Format('echo $$; exec ping -c %d -W 2 -O %s 2>&1', [ACount, AHost])); // Muestra el pid, ejecuta ping con N pings, timeout 2 s, informando de los fallos; 2>&1 une errores con la salida
  {$ELSEIF DEFINED(ANDROID)} // Comando para Android
  Cmd := UTF8String(Format('echo $$; exec /system/bin/ping -c %d -W 2 %s 2>&1', [ACount, AHost])); // Igual que en Linux pero con la ruta completa del ping de Android y sin la opcion -O
  {$ELSE} // Comando para macOS
  Cmd := UTF8String(Format('echo $$; exec ping -c %d -W 2000 %s 2>&1', [ACount, AHost])); // Igual, pero con el timeout en milisegundos
  {$ENDIF} // Fin de la separacion por plataforma
  Mode := 'r'; // Abrir la tuberia en modo lectura

  Stream := c_popen(MarshaledAString(PAnsiChar(Cmd)), MarshaledAString(PAnsiChar(Mode))); // Ejecuta el comando y abre la tuberia
  if Stream = nil then // Si popen fallo...
    raise EPingError.Create('No se pudo ejecutar el comando ping'); // ...lanza una excepcion
  try
    Acc := ''; // Acumulador de la linea actual vacio
    while c_fgets(@Buf[0], SizeOf(Buf), Stream) <> nil do // Lee trozos de la tuberia hasta que se acabe la salida
    begin
      Chunk := string(UTF8String(PAnsiChar(@Buf[0]))); // Convierte el trozo de UTF-8 a string de Delphi
      Acc := Acc + Chunk; // Lo anade a la linea en construccion
      if (Acc <> '') and (Acc[Length(Acc)] = #10) then // Si la linea termina en salto de linea, esta completa...
      begin
        HandleLine(TrimRight(Acc)); // ...se trata sin el salto de linea
        Acc := ''; // Se vacia el acumulador para la siguiente linea
      end; // Fin del tratamiento de linea completa
    end; // Fin del bucle de lectura
    if Acc <> '' then // Si quedo texto sin salto de linea final...
      HandleLine(TrimRight(Acc)); // ...tambien se trata
  finally
    FLock.Enter; // Entra en la seccion critica
    try
      FPid := 0;   // el proceso ya termino: evita enviar kill a un pid reutilizado
    finally
      FLock.Leave; // Sale de la seccion critica
    end;
    c_pclose(Stream); // Cierra la tuberia y espera al proceso
  end;
end; // Fin de RunPingProcess (Linux/macOS/Android)
{$ENDIF} // Fin del codigo comun a Linux, macOS y Android

end. // Fin de la unidad