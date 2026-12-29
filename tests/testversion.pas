unit TestVersion;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, LazUpdate.Version;

type
  TTestVersion = class(TTestCase)
  private
    procedure CheckCompare(const A, B: string; AExpected: Integer);
    procedure CheckInvalid(const AText: string);
    procedure CheckCopiedFile(const AFolder: UnicodeString);
  published
    procedure ComparesNumerically;
    procedure MissingSegmentsAreZero;
    procedure RejectsInvalidText;
    procedure AcceptsSurroundingSpaces;
    procedure ReadsVersionFromPlainPath;
    procedure ReadsVersionFromAccentedPath;
    procedure ReadsVersionFromNonAnsiPath;
    procedure FileWithoutVersionInfo;
    procedure MissingFile;
  end;

implementation

procedure CopyHandle(ASource, ADest: THandle);
var
  Buffer: array[0..65535] of Byte;
  Count: LongInt;
begin
  Buffer[0] := 0;
  repeat
    Count := FileRead(ASource, Buffer, SizeOf(Buffer));
    if Count > 0 then
      if FileWrite(ADest, Buffer, Count) <> Count then
        raise Exception.Create('Falha ao copiar o arquivo');
  until Count <= 0;
end;

procedure TTestVersion.CheckCompare(const A, B: string; AExpected: Integer);
var
  VA, VB: TVersionNumber;
begin
  AssertTrue(A, TryParseVersion(A, VA));
  AssertTrue(B, TryParseVersion(B, VB));
  AssertEquals(A + ' x ' + B, AExpected, CompareVersionNumbers(VA, VB));
  AssertEquals(B + ' x ' + A, -AExpected, CompareVersionNumbers(VB, VA));
end;

procedure TTestVersion.CheckInvalid(const AText: string);
var
  V: TVersionNumber;
begin
  AssertFalse('"' + AText + '"', TryParseVersion(AText, V));
end;

procedure TTestVersion.ComparesNumerically;
begin
  CheckCompare('1.0.0', '1.0.1', -1);
  CheckCompare('1.0.9', '1.0.10', -1);
  CheckCompare('1.9.0', '1.10.0', -1);
  CheckCompare('2.0.0', '1.99.99', 1);
  CheckCompare('1.0.0.1', '1.0.0.2', -1);
end;

procedure TTestVersion.MissingSegmentsAreZero;
begin
  CheckCompare('1.0.0', '1.0.0.0', 0);
  CheckCompare('1', '1.0.0.0', 0);
  CheckCompare('1.0', '1.0.0.1', -1);
end;

procedure TTestVersion.RejectsInvalidText;
begin
  CheckInvalid('');
  CheckInvalid('   ');
  CheckInvalid('.');
  CheckInvalid('1.');
  CheckInvalid('.1');
  CheckInvalid('1..2');
  CheckInvalid('1.-5');
  CheckInvalid('+1.0');
  CheckInvalid('$10.0');
  CheckInvalid('1. 0');
  CheckInvalid('1.0.1-beta');
  CheckInvalid('1.0.0.0.0');
  CheckInvalid('99999999999');
  CheckInvalid('99999999999999999999999999');
  CheckInvalid('<html>login</html>');
end;

procedure TTestVersion.AcceptsSurroundingSpaces;
begin
  CheckCompare(' 1.2.3'#13, '1.2.3', 0);
end;

procedure TTestVersion.CheckCopiedFile(const AFolder: UnicodeString);
var
  Source, Folder, Target: UnicodeString;
  Expected, Version: string;
  HSource, HDest: THandle;
begin
  {$IFNDEF WINDOWS}
  Ignore('Leitura de versão disponível apenas no Windows');
  {$ENDIF}
  Folder := IncludeTrailingPathDelimiter(UnicodeString(GetTempDir(False))) +
    UnicodeString(Format('lazupdate-%d-', [GetProcessID])) + AFolder;
  Target := Folder + PathDelim + 'app.dll';
  // Arquivo pequeno: copiar o próprio executável leva segundos com antivírus
  Source := UnicodeString(GetEnvironmentVariable('SystemRoot')) + '\System32\version.dll';
  AssertTrue('ler original', TryGetFileVersion(Source, Expected));
  AssertTrue('criar pasta', ForceDirectories(Folder));
  try
    HSource := FileOpen(Source, fmOpenRead or fmShareDenyNone);
    HDest := FileCreate(Target);
    try
      AssertTrue('abrir original', HSource <> THandle(-1));
      AssertTrue('criar cópia', HDest <> THandle(-1));
      CopyHandle(HSource, HDest);
    finally
      FileClose(HSource);
      FileClose(HDest);
    end;
    AssertTrue('ler versão', TryGetFileVersion(Target, Version));
    AssertEquals(Expected, Version);
  finally
    DeleteFile(Target);
    RemoveDir(Folder);
  end;
end;

procedure TTestVersion.ReadsVersionFromPlainPath;
begin
  CheckCopiedFile('Update');
end;

procedure TTestVersion.ReadsVersionFromAccentedPath;
begin
  CheckCopiedFile('Atualiza'#$00E7#$00E3'o');
end;

procedure TTestVersion.ReadsVersionFromNonAnsiPath;
begin
  CheckCopiedFile(#$65E5#$672C);
end;

procedure TTestVersion.FileWithoutVersionInfo;
var
  FileName, Version: string;
begin
  FileName := GetTempFileName;
  with TStringList.Create do
  try
    Text := 'sem recurso de versão';
    SaveToFile(FileName);
  finally
    Free;
  end;
  try
    AssertFalse(TryGetFileVersion(UnicodeString(FileName), Version));
    AssertEquals('', Version);
  finally
    DeleteFile(FileName);
  end;
end;

procedure TTestVersion.MissingFile;
var
  Version: string;
begin
  AssertFalse(TryGetFileVersion('nao-existe.exe', Version));
end;

initialization
  RegisterTest(TTestVersion);
end.
