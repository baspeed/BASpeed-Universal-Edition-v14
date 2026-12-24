program BASpeed;

uses
  System.StartUpCopy,
  FMX.Forms,
  Principal in 'Principal.pas' {Form4},
  uPingTest in 'uPingTest.pas',
  uTraceRoute in 'uTraceRoute.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.CreateForm(TForm4, Form4);
  Application.Run;
end.
