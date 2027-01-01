//
// ------------------------------------------------------------------
// - Código fuente de BASpeed Universal Edition v14                 -
// - Versión actual 14.0.2286 beta                                  -
// - Creado por José Ignacio Legido (djnacho de bandaancha.eu)      -
// -                                                                -
// - Colaboradores:                                                 -
// - Usuario MaXiMu de bandaancha.eu (Carlos Estrague)              -
// -                                                                -
// - Fecha de inicio del proyecto: 28-12-2025 / 22:07               -
// - Fecha versión actual: 23-12-2026 / 21:32                       -
// -                                                                -
// - Creado para la comunidad de usuarios de bandaancha.eu y para   -
// - toda la comunidad de internet en general                       -
// -                                                                -
// - Creado usando Delphi 13 Florence                               -
// - Código fuente de libre disposición para todo el mundo          -
// - Partes del código fuente (UPingTest.pas y uTraceRoute.pas)     -
// - creadas con ayuda de la IA Claude (de Antrophic)               -
// ------------------------------------------------------------------


unit Principal;

interface

// librerías de Delphi que usa internamente la aplicación para poder funcionar

uses
  System.SysUtils, System.UITypes, System.Classes,
  FMX.Types, FMX.Forms,
  FMX.Controls.Presentation, FMX.StdCtrls, FMX.Objects, FMX.Edit,
  FMX.ComboEdit, FMX.EditBox, FMX.NumberBox, JaugeCir, System.IOUtils,
  Affichage7Seg, JaugeRect, IdSSLOpenSSLHeaders, IdHTTP, IdIOHandler,
  IdIOHandlerStack, IdSSLOpenSSL, IdComponent, IdSSL,
  FMX.DialogService.Async, FMX.ImgList, System.ImageList, FMX.Controls,
  FMX.Platform, IdFTP, IdExplicitTLSClientServerBase, IdBaseComponent,
  IdFTPCommon, System.Rtti, FMX.Grid.Style, FMX.Grid, FMX.ScrollBox,
  System.Threading, uPingTest, uTraceRoute, FMX.DzHTMLText;

// Ventana principal de la aplicación

type
  TForm4 = class(TForm)
    ToolBar1: TToolBar;                        // Toolbar que se ve en la parte superior de la aplicación
    Image1: TImage;                            // Imagen de la aplicación que se ve en el Toolbar
    Label1: TLabel;                            // Título superior de la aplicación
    GroupBox1: TGroupBox;                      // Grupo de opciones de la conexión
    Label2: TLabel;                            // Título de la selección del tipo de conexión
    ComboEdit1: TComboEdit;                    // Grupo de opciones de selección del tipo de conexión
    Label3: TLabel;                            // Título de las opciones de velocidad
    Label4: TLabel;                            // Título de la velocidad de descarga
    NumberBox1: TNumberBox;                    // Selección numérica de la velocidad de descarga
    Label5: TLabel;                            // Título de la velocidad de subida
    NumberBox2: TNumberBox;                    // Selección numérica de la velocidad de subida
    Label6: TLabel;                            // Título del tipo de conexión a internet del usuario
    ComboEdit2: TComboEdit;                    // Grupo de opciones de selección del tipo de conexión del usuario
    Button1: TButton;                          // Botón para aceptar los datos de conexión del usuario
    Image2: TImage;                            // Imagen para el OK (o Aceptar)
    Panel1: TPanel;                            // Panel donde se incrustan los componentes de las opciones de conexión del usuario
    Rectangle1: TRectangle;                    // Rectángulo que ocupa todo el espacio del panel y que sirve para darle color de fondo al panel (opciones de conexión)
    Panel2: TPanel;
    Ü: TRectangle;                    // Rectángulo que ocupa todo el espacio del panel y que sirve para darle color de fondo al panel (test de velocidad)
    JaugeCir1: TJaugeCir;                      // Medidor analógico semicircular para la velocidad de la conexión
    Label7: TLabel;                            // Título de megabits/s dentro del indicador analógico de velocidad
    Affichage7Seg1: TAffichage7Seg;            // Medidor digital de la velocidad de la conexión
    ComboEdit3: TComboEdit;                          // Botón de inicio / cancelación del test de velocidad
    JaugeRect1: TJaugeRect;                    // Medidor analógico del porcentage de utilización de la conexíón durante el test de descarga
    Timer1: TTimer;                            // Temporizador para mostrar los datos del test de velocidad cada 250 milisegundos
    Label8: TLabel;                            // Título mostrado encima del medidor digital de velocidad
    Label9: TLabel;                            // Título mostrado encima del grupo de opciones de selección del test de velocidad de descarga
    Label10: TLabel;                           // Título mostrado encima del medidor analógico del porcentage de utilización de la conexión durante el test de descarga
    ProgressBar1: TProgressBar;                // Barra de progreso que muestra el avance del test de velocidad
    Label11: TLabel;                            // Imagen que se muestra en el botón de Comenzar / Cancelar el test de velocidad
    ImageList1: TImageList;                     // Lista con imagenes que se usan dentro de la aplicación
    Panel3: TPanel;                             // Panel para la ventana principal de la aplicación
    Rectangle3: TRectangle;                     // Rectángulo que enmarca toda la ventana principal
    Button3: TButton;                           // Botón de iniciar test de velocidad
    Button4: TButton;                           // Botón de iniciar test de ping
    Image3: TImage;                             // Imagen que contiene el logo de la aplicación
    Image4: TImage;                             // Imagen para el botón de test de velocidad
    Image5: TImage;                             // Imagen para el botón de test de ping
    Button5: TButton;                           // Botón para iniciar test de velocidad
    Glyph2: TGlyph;                             // Imagen para el botón de iniciar test de velocidad
    Button2: TButton;                           // Botón atrás del test de velocidad
    Glyph1: TGlyph;                             // Imagen para el botón atrás del test de velocidad
    Panel4: TPanel;                             // Panel para el test de ping
    Rectangle2: TRectangle;                     // Rectángulo que ocupa toda la pantalla del test de ping
    Button6: TButton;                           // Botón iniciar test de ping
    Button7: TButton;                           // Botón atrás de test de ping
    Glyph3: TGlyph;                             // Imagen del botón iniciar test de ping
    Glyph4: TGlyph;                             // Imagen del botón atrás del test de ping
    Edit1: TEdit;                               // Control de edición de texto para introducir el servidor
    Label12: TLabel;                            // Label que identifica el control de edición
    Label13: TLabel;                            // Label que identifica el control numérico
    NumberBox3: TNumberBox;                     // Control numérico que indica el número de pings al test de ping
    StringGrid1: TStringGrid;                   // Tabla de strings para mostrar los datos del test de ping
    StringColumn1: TStringColumn;               // Primera columna de la tabla del test de ping (IP del servidor)
    StringColumn2: TStringColumn;               // Segunda columna de la tabla del test de ping (Ping en milisgundos)
    Panel5: TPanel;                             // Panel para el test de tracert
    Rectangle4: TRectangle;                     // Rectángulo que contiene todos los controles del panel del test de tracert
    Button8: TButton;                           // Botón de comenzar test de tracert
    Glyph5: TGlyph;                             // Imagen del botón comenzar test de tracert
    Button9: TButton;                           // Botón atrás del test de tracert
    Glyph6: TGlyph;                             // Imagen del botón atrás del test de tracert
    Edit2: TEdit;                               // Campo para introducir el servidor en el test de tracert
    Label14: TLabel;                            // Texto para identificar el campo del servidor
    StringGrid2: TStringGrid;                   // Tabla de datos de tracert
    StringColumn3: TStringColumn;               // Columna de número de salto
    StringColumn4: TStringColumn;               // Columna de dirección ip
    StringColumn5: TStringColumn;               // Columna de ping nº1
    StringColumn6: TStringColumn;               // Columna de ping nº2
    StringColumn7: TStringColumn;               // Columna de ping nº3
    Button10: TButton;                          // Botón de test de tracert en la pantalla principal de la app
    Image6: TImage;
    Button11: TButton;
    Image7: TImage;
    Panel6: TPanel;
    Rectangle5: TRectangle;
    Image8: TImage;
    DzHTMLText1: TDzHTMLText;
    Button12: TButton;
    Glyph7: TGlyph;               // Segunda columna de la tabla del test de ping (milisegundos del ping)
    procedure FormCreate(Sender: TObject);      // Rutina que se ejecuta antes de mostrar la ventana principal de la aplicación
    procedure Button1Click(Sender: TObject);    // Rutina que se ejecuta al pulsar el botón de aceptar los parámetros de la conexión del usuario
    procedure Button5Click(Sender: TObject);    // Rutina que se ejecuta al pulsar el botón de Comenzar / Cancelar el test de velocidad
    procedure Timer1Timer(Sender: TObject);     // Temporizador del test de velocidad
    procedure Button3Click(Sender: TObject);    // Eventos de los distintos botones de la aplicación
    procedure Button2Click(Sender: TObject);
    procedure Button4Click(Sender: TObject);
    procedure Button7Click(Sender: TObject);
    procedure Button6Click(Sender: TObject);
    procedure Button9Click(Sender: TObject);
    procedure Button10Click(Sender: TObject);
    procedure Button8Click(Sender: TObject);
    procedure Button12Click(Sender: TObject);
    procedure Button11Click(Sender: TObject);
  private
    { Private declarations }
    FToken: TTraceCancelToken;
  public
    { Public declarations }
  end;

  TDescarga = class(TThread)                                 // Rutina multihilo (multitarea) que realiza el test de descarga
              Download      : TidHTTP;                       // Objeto que permite la conexión a servidores HTTP
              ManagerSSL    : TIdSSLIOHandlerSocketOpenSSL;  // Objeto que maneja las conexiones HTTP y HTTPS
              Enlace        : string;                        // Enlace al archivo de descarga
              Memoria       : TMemoryStream;                 // Objeto que recoge los datos enviados al test de velocidad desde el servidor
              TInicial      : UInt64;                        // Tiempo inicial en el que se inicia el test de velocidad
              TFinal        : UInt64;                        // Tiempo final en el que finaliza el test de velocidad
              TTotal        : UInt64;                        // Tiempo total (duración) del test  de velocidad
              Velocidad     : UInt64;                        // Velocidad medida por el test de velocidad de descarga
              TamArchivo    : UInt64;                        // Tamaño del archivo del test de velocidad
              TPCDescargado : UInt64;                        // Tanto por ciento (TPC) descargado del archivo usado en el test de velocidad

              // Rutina que calcula los datos necesarios del test de velocidad una vez iniciado (velocidad, TPC descargado, etc)
              procedure CalculaDatos(ASender: TObject; AWorkMode: TWorkMode; AWorkCount: Int64);

              // Rutina que ejecuta el test de velocidad en un hilo independiente del programa principal
              protected
              procedure Execute;override;
  end;

function GetConfigPath: string; // Rutina creada por MaXiMu para situar el archivo de configuración de BASpeed en cada sistema operativo
function GetAppVersion: string; // Rutina creada para obtener el número de versión del programa en cada sistema operativo

const
     TAMBUFFER : Int64= 512*1024;        // Tamaño del buffer de memoria que guarda los datos transmitidos desde el servidor del test de velocidad
     NUMHILOS  : Integer= 6;             // Número de hilos simultáneos que se ejecutan en un test de velocidad

var
  Form4: TForm4;                         // Ventana principal del programa
  Test: array[1..6] of TDescarga;        // Array (matriz) de hilos de ejecución del test de descarga
  MaxTPC: Integer;                       // Máximo tanto por ciento de utilización de la velocidad de la conexión
  conexionmax: Double;                   // Variable que permite determinar el tanto por ciento máximo de utilización de la velocidad de conexión
  VMax: UInt64;                          // Variable que va guardando la velocidad máxima del test de velocidad
  VMedia: UInt64;                        // Variable que guarda la suma de todas las velocidades medias del test
  contadortests: UInt32;                 // Contador que guarda el número de veces que se muestra la velocidad media del test
  Ping: TPingTester;                     // Objeto con el que se pueden realizar los tests de ping
  contadorpings: integer;                // Variable con la que sabemos exactamente en cual de los pings nos encontramos


implementation

{$R *.fmx}
{$R *.Macintosh.fmx MACOS}
{$R *.LgXhdpiPh.fmx ANDROID}
{$R *.Windows.fmx MSWINDOWS}

// Rutina creada para obtener el número de versión del programa en cada sistema operativo

function GetAppVersion: string;

var
  AppService: IInterface; // Interface que se conecta con IFMXApplicationService para obtener información de la aplicación

begin
  // La variable AppService se conecta con el interface de la aplicación
  AppService := TPlatformServices.Current.GetPlatformService(IFMXApplicationService);
  // Si logra conectarse el interface
  if Assigned(AppService) then
     Result:=(AppService as IFMXApplicationService).AppVersion // Obtiene el número de versión de la aplicación
  else
      Result:=''; // Si no, devuelve cadena vacia
end;

// Rutina creada por MaXiMu para situar la ruta de acceso al archivo de configuración de BASpeed en todos los sistemas operativos
// Creada por MaXiMu 15-02-2026, comentada por djnacho 15-02-2026

function GetConfigPath: string;
var
  BasePath: string;

begin
  // SE calcula la ruta de acceso si la aplicación es compilada para Windows
  {$IFDEF MSWINDOWS}
    BasePath := TPath.GetHomePath; // normalmente apunta a AppData\Roaming
    BasePath := TPath.Combine(BasePath, 'AppData\Local');
  {$ENDIF}

  // Se calcula la ruta de accesso si la aplicación es compilada para Linux
  {$IFDEF LINUX}
    BasePath := GetEnvironmentVariable('XDG_CONFIG_HOME');
    if BasePath = '' then
      BasePath := TPath.Combine(TPath.GetHomePath, '.config');
  {$ENDIF}

  // Se calcula la ruta de accesso si la aplicación es compilada para Android
  {$IFDEF ANDROID}
    BasePath := TPath.GetDocumentsPath;
  {$ENDIF}

  // Se calcula la ruta de acceso si la aplicación es compilada para Mac OS X
  {$IFDEF MACOS}
    BasePath := TPath.Combine(TPath.GetHomePath, 'Library/Application Support');
  {$ENDIF}

  // Al resultado del cálculo de la ruta de acceso, se le añade la carpeta baspeed al final
  Result := TPath.Combine(BasePath, 'baspeed');

  //Si la carpeta donde se va a crear el archivo de configuración no existe
  if not DirectoryExists(Result) then
    ForceDirectories(Result);    // Crea la carpeta en la ruta indicad
  Result := TPath.Combine(Result, 'baspeed.cfg');   // Devuelve la ruta final completa al archivo de configuración
end;

// Rutina de ejecución de cada hilo del test de descarga del test de velocidad

procedure TDescarga.Execute;

begin
     Velocidad:=0;          // Se establece la velocidad a 0 al inicio del test
     Download:=TIdHTTP.Create; // Crea el objeto que permite acceder al protocolo HTTP
     // Se establece un agente de usuario (User Agent) estándar para evitar que determinados servidores bloqueen el test con el User Agent estándar que usan los componentes Indy
     Download.Request.UserAgent:='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36';
     Download.OnWork:=CalculaDatos; // Se establece la rutina que se ejecuta cada vez que se llene el buffer de datos
     Memoria:=TMemoryStream.Create; // Crea el buffer de memoria para el hilo de ejecución
     Memoria.SetSize(TAMBUFFER);    // Establece el tamaño de buffer de memoria al valor establecido en TAMBUFFER
     ManagerSSL:=TIdSSLIOHandlerSocketOpenSSL.Create;       // Crea el objeto que permite manejar los protocolos HTTP y HTTPS
     ManagerSSL.SSLOptions.Method:=TIdSSLVersion.sslvTLSv1_2;  // En caso de usar HTTPS se usa el protocolo TLS v1.2 (estándar actual para conexiones HTTPS)
     ManagerSSL.ConnectTimeout:=5000;                          // Tiempo máximo hasta fallo por tiempo de espera hasta conexión con el servidor
     ManagerSSL.ReadTimeout:=5000;                             // Tiempo máximo hasta fallo por tiempo de espera hasta lectura de datos desde el servidor
     ManagerSSL.RecvBufferSize:=TAMBUFFER;                     // Se establece que el tamaño del buffer de lectura es el establecido en la constante TAMBUFFER
     Download.IOHandler:=ManagerSSL;                           // Se establece que el operador de la conexión es el objeto que permite usar los protocolos HTTP y HTTPS
     case Form4.ComboEdit3.ItemIndex of                        // Establece los enlaces a los distintos servidores dependiendo del test de velocidad elegido
          0 : Enlace:='https://testvelocidad.eu/speed-test/download.bin';
          1 : Enlace:='https://es.download.nvidia.com/Windows/581.80/581.80-desktop-win10-win11-64bit-international-dch-whql.exe';
          2 : Enlace:='http://ipv4.download.thinkbroadband.com/1GB.zip';
          3 : Enlace:='https://pub-821312cfd07a4061bf7b99c1f23ed29b.r2.dev/3dicons-png-dynamic-1.0.0.zip';
          4 : Enlace:='https://mad.download.datapacket.com/1000mb.bin';
          5 : Enlace:='https://lon.download.datapacket.com/1000mb.bin';
          6 : Enlace:='https://lon.speedtest.clouvider.net/1g.bin';
     end;
     Download.Head(Enlace);                                        // Descarga la cabecera (información) del enlace seleccionado
     TamArchivo:=Download.Response.ContentLength;                  // Establece que el tamaño del archivo es el valor devuelto por el servidor en ContentLength
     TInicial:=GetTickCount64;                                     // Establece el contador de intentos de conexión a 1
     try
        Download.Get(Enlace,Memoria);                        // Intenta descarga el archivo
     except
           on Exception do
                          begin
                               ManagerSSL.Close;                              // En caso de fallo cierra la conexión SSL
                               Download.Disconnect;                           // Y desconecta del servidor HTTP/HTTPS
                          end;
     end;
     Memoria.Free;                                                 // Libera la memoria asignada al buffer de memoria del hilo
     ManagerSSL.Free;                                              // Libera la memoria asignada al objeto que maneja las conexiones HTTP y HTTPS
     Download.Free;                                                // Libera la memoria asignada al objeto que permite la conexión a servidores HTTP y HTTPS
     Terminate;                                                    // Termina la ejecución del hilo asignando TRUE a la variable terminated del hilo
end;

// Rutina que realiza los cálculos de datos para el test de velocidad

procedure TDescarga.CalculaDatos(ASender: TObject; AWorkMode: TWorkMode; AWorkCount: Int64);

begin
     if (Terminated) then
        begin
             ManagerSSL.Close;                     // Si se ha terminado el test cierra la conexión SSL
             Download.Disconnect;                  // Y desconecta del servidor HTTP/HTTPS
        end
     else
         begin
              Memoria.Seek(0,soFromBeginning);     // Vuelve a apuntar el puntero del buffer al principio del buffer de memoria
              TFinal:=GetTickCount64;              // Calcula el tiempo final desde que se inició el test (en milisegundos desde que se inició por última vez el sistema)
              TTotal:=TFinal - TInicial;           // El tiempo total es la resta del tiempo final y tiempo inicial
              Velocidad:=(AWorkCount div TTotal)*8;   // La velocidad media es la división del número total de datos descargados entre el tiempo transcurrido y multiplicado por 8 para que el resultado sea en Kilobit/s
              TPCDescargado:=(AWorkCount*100) div TAMArchivo; // El tanto por ciento descargado del archivo es el número de bytes descargados multiplados por cien y dividido el resultado entre el tamaño total del archivo
         end;
end;

// Rutina que se ejecuta al pulsar el botón de aceptar los datos de conexión del usuario.

procedure TForm4.Button10Click(Sender: TObject);
begin
     Panel5.Visible:=True;
     Panel3.Visible:=False;
end;

procedure TForm4.Button11Click(Sender: TObject);
begin
     Panel6.Visible:=True;
     Panel3.Visible:=False;
end;

procedure TForm4.Button12Click(Sender: TObject);
begin
     Panel6.Visible:=False;
     Panel3.Visible:=True;
end;

procedure TForm4.Button1Click(Sender: TObject);

var
   configuracion: TStringList;        // Los datos de la conexión se guarda en una lista de cadenas de caracteres
   ruta: string;

begin
     configuracion:=TStringList.Create;  // Crea la lista de cadenas de caracteres
     configuracion.Add(ComboEdit1.ItemIndex.ToString);    // Añade el tipo de conexión
     configuracion.Add(NumberBox1.Value.ToString);        // Añade la velocidad de descarga de la conexión
     configuracion.Add(NumberBox2.Value.ToString);        // Añade la velocidad de subida de la conexión
     configuracion.Add(ComboEdit2.ItemIndex.ToString);    // Añade el operador de la conexión
     ruta:=GetConfigPath;                                 // Ruta al archivo de configuración de BASpeed
     configuracion.SaveToFile(ruta);   // Graba el archivo de configuración en el equipo
     configuracion.Free;     // Libera la memoria dedicada los datos de la conexión del usuario
     Panel1.Visible:=False;  // El panel 1 (opciones de la conexión) se oculta
     Panel2.Visible:=False;   // El panel 2 (test de descarga) se oculta
     Panel3.Visible:=True;    // El panel 3 (ventana principal) se hace visible
end;

// Rutina que activa el test de velocidad al dar el botón de comenzar test de velocidad

procedure TForm4.Button5Click(Sender: TObject);

var
   contador: Integer;                 // Contador de hilos de ejecución
   SharedStream: TMemoryStream;
   TestFileSize: Integer;

begin
     case ComboEdit3.ItemIndex of
          0..7: begin
                     // Primero se comprueba si hay algún test de velocidad activo. Para ello se comprueba si alguna de las variables de la matriz del test
                     // de velocidad tiene asignada una zona de memoria (lo cual indica que ese hilo en concreto está activo). Si hay alguno activo se desconecta
                     // cualquier transferencia y se termina el hilo de ejecución (se cancela el test de velocidad)

                     // Si alguno de los hilos de ejecución aún está activo
                     if Assigned(test[1]) or Assigned(test[2]) or Assigned(test[3]) or Assigned(test[4]) or Assigned(test[5]) or Assigned(test[6]) then
                        begin
                             // Comprueba cada hilo de ejecución
                             for contador := 1 to 6 do
                             // Si aún está activo
                             if Assigned(test[contador]) then
                                begin
                                     test[contador].Terminate;          // Termina la ejecución del hilo
                                end;
                        end
                     else
                         // En caso de no tener ningún hilo de ejecución activo, se activan todos los hilos de ejecución y se da comienzo al test de velocidad
                         begin
                              conexionmax:=0;   // Se establece el porcentaje máximo de utilización de la conexión a 0
                              Glyph2.ImageIndex:=1;   // El icono que aparece en el botón es el de cancelar el test
                              Button5.Text:='            Cancelar test';     // Se cambia el mensaje del botón a Cancelar test de velocidad
                              MaxTPC:=Trunc(NumberBox1.Value);                // El máximo valor para calcular el porcentaje de utilización de conexión es el valor de la velocidad de descarga de la conexión
                              Timer1.Enabled:=True;                           // Se activa el temporizador para empezar a mostrar los datos
                              VMax:=0;                                        // La velocidad máxima del test se pone a 0
                              VMedia:=0;                                      // La velocidad media del test se pone a 0
                              contadortests:=0;                               // El contador de veces que se muestra la velocidad media se pone a 0
                              // Activa todos los hilos de ejecución
                              for contador := 1 to NUMHILOS do
                                  begin
                                       test[contador]:=TDescarga.Create(True); // Crea el hilo de ejecución en modo de espera
                                       test[contador].Start;                   // Inicia el hilo de ejecución (método Execute de TDescarga)
                                  end;
                         end;
                end;
     end;
end;

procedure TForm4.Button6Click(Sender: TObject);

var
   contador: Integer;                 // Contador de filas

begin
     If (Ping.IsRunning=False) then   // Si el test de ping no se está ejecutando en ese momento
        begin
             if (Edit1.Text<>'') then    // Si la dirección del servidor o la IP no está vacia
                begin
                     Button6.Text:='         Cancelar Test';    // Cambia el texto del botón de comenzar test
                     Glyph3.ImageIndex:=1;             // Cambia la imagen del botón de comenzar test
                end;
             contador:=0;                      // Inicializa el contador de filas
             contadorpings:=0;                 // Inicializa el contador de pings
             while (contador<30) do            // Si el contador de filas es menor de 30
                   begin
                        StringGrid1.Cells[0,contador]:='';       // En el recuadro de la primera columna, fila definida por contador, se pone la cadena como vacia
                        StringGrid1.Cells[1,contador]:='';       // En el recuadro de la segunda columna, fila definida por contador, se pone la cadena como vacia
                        Inc(contador);                           // Incrementa el contador de filas
                   end;
             Ping.Start(Edit1.Text,Round(NumberBox3.Value));     // Inicia test de ping
        end
     else
         Ping.Cancel;                                            // Si se estaba ejecutando un test de ping, entonces se cancela
end;

procedure TForm4.Button7Click(Sender: TObject);
begin
     Panel4.Visible:=False;
     Panel3.Visible:=True;
end;

procedure TForm4.Button8Click(Sender: TObject);

var
   fila,columna: integer; // Contador de filas y columnas de la tabla del test de tracert

begin
     If Assigned(FToken) then         // Si está asignado el token (test en ejecución)
        begin
             Button8.Text:='         Comenzar Test';       // Reestablece el texto del botón comenzar test
             Glyph5.ImageIndex:=4;                         // Reestablece la imagen del botón
             FToken.Cancel;                                // Cancela el test
        end
     else
         begin
              If (Edit2.Text='') then                      // Comprueba que el campo de dirección del servidor no esté vacio
                 // Muestra un mensaje si el campo de direccción del servidor está vacio
                 TDialogServiceAsync.MessageDialog('Hay que introducir un nombre de servidor o una IP válida'
                           ,TMsgDlgType.mtInformation,
                           [TMsgDlgBtn.mbOK],TMsgDlgBtn.mbOK,0)
              else
                  begin
                       // Borra toda la tabla
                       for fila:=0 to 29 do
                           for columna := 0 to 4 do
                               StringGrid2.Cells[columna,fila]:='';

                       // Cambia el botón a cancelar test por si el usuario quiere cancelarlo antes de acabar
                       Button8.Text:='         Cancelar Test';
                       Glyph5.ImageIndex:=1;

                       // Crea un token de ejecución del test
                       FToken := TTraceCancelToken.Create;     // Un token nuevo por cada traza
                       var Tok := FToken;                      // Copia local para el hilo
                       // Ejecuta la tarea del test de velocidad en paralelo al hilo del programa principal
                       TTask.Run(
                                 procedure
                                 begin
                                      try
                                         // Ejecuta la rutina del test de tracert al servidor indicado, con un máximo de 30 saltos,3 pings por salto, y un
                                         // timeout de 2000 milisegundos de espera, sin resolución de nombres inversa
                                         TraceRoute(Edit2.Text, 30, 3, 2000, False,
                                         // Esta rutina es la que muestra en la tabla los datos del test
                                         procedure (const Hop: TTraceHop; var Cancel: Boolean)
                                                   begin
                                                        // Sincroniza el hilo del test con los controles de la ventana de la app
                                                        TThread.Queue(nil,
                                                        procedure
                                                                 begin
                                                                      StringGrid2.Cells[0,Hop.TTL-1]:=Hop.TTL.ToString;                     // Muestra número de salto
                                                                      StringGrid2.Cells[1,Hop.TTL-1]:=Hop.Address;                          // Muestra dirección IP
                                                                      case Round(Hop.RTT[0]) of
                                                                           -1: StringGrid2.Cells[2,Hop.TTL-1]:='*';                         // Muestra * si hay timeout o innacesible
                                                                      else
                                                                          StringGrid2.Cells[2,Hop.TTL-1]:=Round(Hop.RTT[0]).ToString+'ms';  // Muestra el ping en milisegundos
                                                                      end;
                                                                      case Round(Hop.RTT[1]) of
                                                                           -1: StringGrid2.Cells[3,Hop.TTL-1]:='*';                         // Muestra * si hay timeout o innacesible
                                                                      else
                                                                          StringGrid2.Cells[3,Hop.TTL-1]:=Round(Hop.RTT[1]).ToString+'ms';  // Muestra el ping en milisegundos
                                                                      end;
                                                                      case Round(Hop.RTT[2]) of
                                                                           -1: StringGrid2.Cells[4,Hop.TTL-1]:='*';                         // Muestra * si hay timeout o innacesible
                                                                      else
                                                                          StringGrid2.Cells[4,Hop.TTL-1]:=Round(Hop.RTT[2]).ToString+'ms';  // Muestra el ping en milisegundos
                                                                      end;

                                                                 end);
                                                   end,Tok);                           // Token como último parámetro
                                      finally
                                             // Al acabar el test pon todos los valores del test al estado inicial
                                             TThread.Queue(nil,
                                             procedure
                                                      begin
                                                           FToken.Free;                  // Se libera al terminar el hilo
                                                           FToken :=nil;
                                                           Button8.Text:='         Comenzar Test';    // Cambia el texto del botón comenzar test a su estado original
                                                           Glyph5.ImageIndex:=4;                      // Cambia la imagen del botón por la original
                                                      end);
                                      end;
                                 end);
                  end;
         end;
end;

procedure TForm4.Button9Click(Sender: TObject);
begin
     Panel5.Visible:=False;           // Test de tracert oculto
     Panel3.visible:=True;            // Pantalla principal visible
end;

procedure TForm4.Button2Click(Sender: TObject);
begin
     Panel2.Visible:=False;           // Test de velocidad oculto
     Panel3.Visible:=True;            // Pantalla principal visible
end;

procedure TForm4.Button3Click(Sender: TObject);
begin
  Panel3.Visible:=False;              // Pantalla principal oculta
  Panel2.Visible:=True;               // Test de velocidad visible
end;

procedure TForm4.Button4Click(Sender: TObject);
begin
     Panel3.Visible:=False;           // Oculta la ventana principal de BASpeed
     Panel4.Visible:=True;            // Muestra la pantalla del test de ping
end;

// Rutina que se ejecuta cuando se crea la ventana principal de la aplicación y antes de mostrar la ventana

procedure TForm4.FormCreate(Sender: TObject);

var
   configuracion: TStringList; // Lista de cadena de caracteres que guarda el fichero de configuración de BASpeed
   ruta: string;
   version: string;

begin
      ruta:=GetConfigPath;        // Ruta al archivo de configuración de BASpeed
      {$IFDEF LINUX}
      version:='14.2.3369';      // Obtiene la version interna del programa del ejecutable (En Linux hay que especificar literalmente el número de versión, el numero de revisión y la build)
      {$ENDIF}
      {$IFDEF MSWINDOWS}
      version:=GetAppVersion+'.3369'; // Obtiene la version interna del programa del ejecutable (En Windows la build hay que especificarla literalmente)
      {$ENDIF}
      {$IFDEF MACOS}
      version:=GetAppVersion;     // Obtiene la version interna del programa del ejecutable (Mac OS X)
      {$ENDIF}
      {$IFDEF ANDROID}
      version:=GetAppVersion;     // Obtiene la version interna del programa del ejecutable (Android)
      {$ENDIF}
      Label1.Text:=Label1.Text+version;
     // Si se está compilando la aplicación para Android
     {$IFDEF ANDROID}
     // Situa la ruta a las librerias OpenSSL en el directorio /data/data/<application ID>/files (Donde se guardan los documentos internos de la aplicación)
     IdOpenSSLSetLibPath(TPath.GetDocumentsPath);
     {$ENDIF}
     // En caso de no compilarse la aplicación para Android, la ruta de acceso es la carpeta donde se encuentre la aplicación
     JaugeCir1.Valeur:=0;        // Indicador analógico de velocidad a 0
     JaugeRect1.Valeur:=0;       // Indicador analógico de porcentaje de utilización de velocidad de conexión a 0
     JaugeRect1.Maxi:=100;       // Valor máximo del indicador de porcentaje de utilización de velocidad de conexión
     JaugeRect1.Mini:=0;         // Valor mínimo del indicador de porcentaje de utilización de velocidad de conexión
     ProgressBar1.Value:=0;      // Barra de progreso del test de velocidad a 0
     if FileExists(ruta,false) then
        begin
             configuracion:=TStringList.Create; // Crea la lista de cadena de caracteres
             configuracion.LoadFromFile(ruta); // Carga el fichero de configuración en la lista de cadenas
             ComboEdit1.ItemIndex:=configuracion[0].ToInteger; // Carga el valor del tipo de conexión
             NumberBox1.Value:=configuracion[1].ToInteger;     // Carga la velocidad de descarga
             NumberBox2.Value:=configuracion[2].ToInteger;     // Carga la velocidad de subida
             ComboEdit2.ItemIndex:=configuracion[3].ToInteger; // Carga el operador de la conexión
             configuracion.Free;                               // Libera la memoria asignada a la lista de cadenas de caracteres
             Panel1.Visible:=False;                            // El panel 1 (configuración de la conexión) se oculta
             Panel2.Visible:=False;                             // El panel 2 (test de velocidad) se oculta
             Panel3.Visible:=True;                              // El panel 3 (pantalla principal de la aplicación) se hace visible
             Panel4.Visible:=False;                             // El panel 4 (test de ping) se oculta
             Panel5.Visible:=False;                             // El panel 5 (test de tracert) se oculta
             Panel6.Visible:=False;                             // El panel 6 (info del programa) se oculta
        end
     else
         begin
              Panel1.Visible:=True;                             // El panel de opciones se hace visible
              Panel2.Visible:=False;                            // El panel 2 (test de velocidad)se hace oculta
              Panel3.Visible:=False;                            // El panel 3 (pantalla principal de la aplicación) se oculta
              Panel4.Visible:=False;                            // El panel 4 (test de ping) se oculta
              Panel5.Visible:=False;                            // El panel 5 (test de tracert) se oculta
              Panel6.Visible:=False;                            // El panel 6 (info del programa) se oculta
         end;
     Ping:=TPingTester.Create;                                  // Crea el objeto que permite test de pings
     Ping.OnReply:=procedure(const R:TPingReply)                // Define lo que ocurre cada vez que se realiza un ping a un servidor
                   begin
                        case R.Status of
                             psSuccess:                         // Si la respuesta es un ping con éxito
                                       begin
                                            StringGrid1.Cells[0,contadorpings]:=R.IP; // Se escribe la IP en la primera columna
                                            StringGrid1.Cells[1,contadorpings]:=Round(R.TimeMs).ToString; // Se escribe el tiempo de ping (en milisegundos) en la segunda columna
                                            Inc(contadorpings); // Incrementa el contador de pings
                                       end;
                             psTimeout:                         // Si la respuesta es fuera de tiempo
                                       begin
                                            StringGrid1.Cells[0,contadorpings]:='----'; // Se escribe '----' en la columna de las IP's
                                            StringGrid1.Cells[1,contadorpings]:='Sin Respuesta';  // Se escribe 'Sin Respuesta' en la columna del tiempo de ping
                                            Inc(contadorpings); // Incrementa el contador de pings
                                       end;
                             psUnreachable:                    // Si la respuesta es servidor inaccesible
                                           begin
                                                StringGrid1.Cells[0,contadorpings]:='----';   // Se escribe '----' en la columna de las IP's
                                                StringGrid1.Cells[1,contadorpings]:='Inaccesible';  // Se escribe 'Inaccesible en la columna del tiempom de ping
                                                Inc(contadorpings); // Incrementa el contador de pings
                                           end;
                        end;
                   end;
     Ping.OnFinished:=procedure(const S:TPingSummary)               // Si el test ha terminado (con éxito, o bien cancelado por el usuario)
                      begin
                           // Muestra cuadro con información para el usuario
                           TDialogServiceAsync.MessageDialog('Test de ping finalizado'#10+
                           'Paquetes recibidos: '+S.Received.ToString+' paquetes'+#10+
                           'Paquetes solicitados: '+S.Requested.ToString+' paquetes'+#10+
                           'Paquetes perdidos: '+S.Lost.ToString+' paquetes'+#10+
                           'Porcentaje de paquetes perdidos: '+Round(S.LossPercent).ToString+'%'+#10+
                           'Tiempo de ping mínimo: '+Round(S.MinMs).ToString+' ms'+#10+
                           'Tiempo de ping medio: '+Round(S.AvgMs).ToString+' ms'+#10+
                           'Tiempo de ping máximo: '+Round(S.MaxMs).ToString+' ms',TMsgDlgType.mtInformation,
                           [TMsgDlgBtn.mbOK],TMsgDlgBtn.mbOK,0);
                           Button6.Text:='         Comenzar Test'; // Cambia texto del botón comenzar test
                           Glyph3.ImageIndex:=3;          // Cambia imagen del botón comenzar test
                      end;

     {$IF DEFINED(ANDROID)}
     // Las siguientes lineas se disponen de esta forma únicamente en android ya que Android no sigue las métricas estándar sino las suyas
     // propias, por lo que hay que decirle claramente las dimensiones de determinados controles, para que aparezcan correctamente en pantalla

     StringGrid1.Width:=Form4.Width-20;                                // Ancho de la tabla del test de ping
     StringColumn1.Width:=StringGrid1.Width-160;                       // Ancho de la columna de la direccion IP (test de ping)
     StringColumn2.Width:=100;                                         // Ancho de la columna del ping (test de ping)
     StringGrid2.Width:=Form4.Width-20;                                // Ancho de la tabla del test de tracert
     StringColumn3.Width:=40;                                          // Ancho de la columna del número de salto
     StringColumn4.Width:=StringGrid1.Width-stringcolumn3.Width-215;   // Ancho de la columna de la dirección IP (test de tracert)
     StringColumn5.Width:=50;                                          // Ancho de la columna del primer ping (test de tracert)
     StringColumn6.Width:=50;                                          // Ancho de la columna del segundo ping (test de tracert)
     StringColumn7.Width:=50;                                          // Ancho de la columna del tercer ping (test de tracert)
     {$ENDIF}
     
     Button6.Width:=Form4.Width-180;                                // Establece el ancho del botón comenzar test de ping
     Button7.Width:=Form4.Width-Button6.Width-40;                   // Establece el ancho del botón atrás en el test de ping
     Button8.Width:=Form4.Width-180;                                // Establece el ancho del botón comenzar test de ping
     Button9.Width:=Form4.Width-Button6.Width-40;                   // Establece el ancho del botón atrás en el test de ping
     Button8.Text:='         Comenzar Test';                        // Establece el texto del botón comenzar test de tracert
     Button5.Width:=Form4.Width-180;                                // Establece el ancho del botón de comenzar test de tracert
     Button2.Width:=Form4.Width-Button5.Width-40;                   // Establece el ancho del botón de atrás en el test de tracert
end;

// Rutina que se ejecuta cada 250 milisegundos para mostrar al usuario la información del test de velocidad

procedure TForm4.Timer1Timer(Sender: TObject);

var
   vtotal      : UInt64;             // Velocidad total suma de la velocidad alacanzada por todos los hilos de ejecución
   contador    : Integer;            // Contador de hilos de ejecución
   tpcconexion : Double;             // Tanto por ciento de utilización de la conexión
   suma        : Double;             // Suma de los porcentajes de descarga de cada hilo
   hilosactivos : integer;           // Número de hilos de descarga activos

begin
     vtotal:=0;                      // Se asigna la velocidad total a 0
     contador:=1;                    // Contador de hilos de ejecución a 1
     repeat
           // Se suma la velocidad de cada hilo de ejecución (VTotal=Velocidad media del test cada 250 milisegundos)
           // Sólo se realiza la suma de velocidades si el hilo de ejecución aún no ha terminado. Si ha terminado, no se realiza la suma de la velocidad ya que
           // el resultado saldría falseado cuando fueran acabando los hilos
           if (test[contador].Terminated=False) then
              vtotal:=vtotal+test[contador].Velocidad;
           if (vtotal>VMax) then                    // Si la velocidad media del test en este momento supera la velocidad máxima medida en este test
              VMax:=vtotal;                         // Se asigna la velocidd máxima del test a la variable VMax
           Inc(contador,1);                         // Incrementa el número de hilo de ejecución en una unidad
     until (contador>NUMHILOS);                     // Repetir hasta que se llegue al número máximo de hilos
     if (vtotal>VMax) then                          // Si la velocidad media del test en este momento supera la velocidad máxima medida en este test
              VMax:=vtotal;                         // Se asigna la velocidd máxima del test a la variable VMax
     VMedia:=VMedia+vtotal;                         // Se calcula la suma de todas las velocidades medias del test de velocidad
     Inc(contadortests,1);                          // Incrementa el número de visualizaciones de la velocidad media del test de velocidad
     Affichage7Seg1.Valeur:=Format('%.8d',[vtotal]);   // Se asigna el valor de vtotal al indicador digital de velocidad con un formato de 8 dígitos
     JaugeCir1.Valeur:=vtotal/1000;                    // Se asigna el valor de vtotal/1000 (para mostrar la velocidad en megabit/s) al indicador analógico de velocidad
     tpcconexion:=((vtotal/1000)*100)/MaxTPC;          // Se calcula el tanto por ciento de utilización de la conexión
     if (tpcconexion>conexionmax) then                 // Si el valor del TPC de utilización de la conexión es mayor que el valor máximo anterior
        conexionmax:=tpcconexion;                      // Entonces el valor de TPC de utilización de la conexión pasa a ser ese valor máximo
     // Se calcula el progreso del test de velocidad

     contador:=1; // Contador de hilos de ejecución del test de velocidad = 1
     suma:=0;     // Suma de los porcentajes de descarga totales de los 6 hilos de ejecución = 0
     hilosactivos:=0;
     while (contador<=6) do // Mientras el contador de hilos de ejecución no llegue a 7 (se quede como máximo a 6)
           begin
                if (Test[contador].Terminated=False) then    // Si el hilo de ejecución no ha finalizado
                   begin
                        suma:=suma+Test[contador].TPCDescargado;   // Se suma el porcentaje de descarga del hilo a la variable suma
                        inc(hilosactivos);
                   end
                else
                    suma:=suma+100;                          // Si el hilo ha terminado se suma directamente 100
                Inc(contador);                               // Incrementa el número de hilo de ejecución
           end;
     suma:=suma/6;                                           // El porcentaje total corresponde a la suma de los 6 porcentajes y se devide por 6
     ProgressBar1.Value:=suma;                               // Se traslada ese valor a la barra de progreso de porcentaje de progreso del test
     Label11.Text:='Progreso '+Round(suma).ToString+'% Hilos: '+hilosactivos.tostring;     // Se traslada ese valor a la etiqueta que muestra el valor en pantalla
     JaugeRect1.Valeur:=tpcconexion; // Se muestra el valor del tanto por ciento de utilización de la conexión

     // Si todos los hilos de ejecución han terminado su tarea
     if (Test[1].Terminated=True) and (Test[2].Terminated=True) and (Test[3].Terminated=True) and (Test[4].Terminated=True) or
        (Test[5].Terminated=True) and (Test[6].Terminated=True) then
        begin
             Timer1.Enabled:=False;   // Se desactiva el temporizador para mostrar datos del test de velocidad
             // Libera y anula todos los hilos de ejecución del test de velocidad
             for contador := 1 to 6 do
                 FreeAndNil(test[contador]);
             JaugeCir1.Valeur:=0;           // Indicador analógico de velocidad a 0
             JaugeRect1.Valeur:=0;          // Indicador analógico de porcentaje de utilización de la conexión a 0
             ProgressBar1.Value:=0;         // Barra de progreso del test de velocidad a 0
             Label11.Text:='Progreso 0% - Hilos: 0';   // Inicializa de nuevo el texto dentro de la barra de progreso a 0
             Affichage7Seg1.Valeur:='00000000';           // Inicializa el indicador digital de la velocidad de conexión a 0
             Glyph2.ImageIndex:=0;                        // El icono del botón se cambia para indicar que puede realizar otro test de velocidad
             Button5.Text:='                Comenzar test';  // Inicializa el texto del botón a Comenzar test de velocidad
             // Muestra en pantalla un informe con los datos del test de velocidad, haya este finalizado, o haya sido cancelado por el usuario
             TDialogServiceAsync.MessageDialog('Test finalizado'#10+
                                          'Test utilizado: '+ComboEdit3.Text+#10+
                                          'Velocidad máxima: '+VMax.ToString+' Kbit/s ('+(VMax div 1000).ToString+' Mbit/s)'#10+
                                          'Velocidad media del test: '+Trunc(VMedia/contadortests).ToString+' Kbit/s ('+(Trunc(VMedia/contadortests) div 1000).ToString+ 'Mbit/s)'#10+
                                          'Porcentaje máximo utilizado de la conexión: '+Trunc(conexionmax).ToString+'%',TMsgDlgType.mtInformation,
                                          [TMsgDlgBtn.mbOK],TMsgDlgBtn.mbOK,0);
        end;
end;

end.
