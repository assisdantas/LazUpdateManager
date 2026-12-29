{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Version;

{$mode objfpc}{$H+}

{ Interpretação, comparação e leitura de versões. Não depende da LCL. }

interface

const
  VersionSegments = 4;

type
  TVersionNumber = array[0..VersionSegments - 1] of Integer;

{ Aceita de 1 a 4 segmentos numéricos separados por ponto. Os segmentos
  ausentes valem zero. Devolve False, sem gerar exceção, para outro formato. }
function TryParseVersion(const AText: string; out AVersion: TVersionNumber): Boolean;

{ Devolve -1, 0 ou 1. }
function CompareVersionNumbers(const A, B: TVersionNumber): Integer;

{ Lê a versão gravada nos recursos de um arquivo. Devolve False se não houver
  informação de versão. Fora do Windows, só lê o próprio executável. }
function TryGetFileVersion(const AFileName: UnicodeString; out AVersion: string): Boolean;

{ Caminho completo do executável em execução. }
function ExecutableFileName: UnicodeString;

implementation

uses
  {$IFDEF WINDOWS}Windows,{$ELSE}fileinfo, versiontypes,{$ENDIF} SysUtils;

function TryParseVersion(const AText: string; out AVersion: TVersionNumber): Boolean;
var
  Text: string;
  I, Segment, Digits: Integer;
  Value: Int64;
begin
  Result := False;
  for I := Low(AVersion) to High(AVersion) do
    AVersion[I] := 0;

  Text := Trim(AText);
  Segment := 0;
  Digits := 0;
  Value := 0;
  for I := 1 to Length(Text) do
    case Text[I] of
      '0'..'9':
        begin
          Value := Value * 10 + Ord(Text[I]) - Ord('0');
          if Value > High(Integer) then
            Exit;
          Inc(Digits);
        end;
      '.':
        begin
          if (Digits = 0) or (Segment = High(AVersion)) then
            Exit;
          AVersion[Segment] := Integer(Value);
          Inc(Segment);
          Digits := 0;
          Value := 0;
        end;
    else
      Exit;
    end;

  if Digits = 0 then
    Exit;
  AVersion[Segment] := Integer(Value);
  Result := True;
end;

function CompareVersionNumbers(const A, B: TVersionNumber): Integer;
var
  I: Integer;
begin
  for I := Low(A) to High(A) do
    if A[I] > B[I] then
      Exit(1)
    else if A[I] < B[I] then
      Exit(-1);
  Result := 0;
end;

{$IFDEF WINDOWS}
function TryGetFileVersion(const AFileName: UnicodeString; out AVersion: string): Boolean;
var
  InfoSize, Ignored: DWORD;
  ValueSize: UINT;
  Buffer, Value: Pointer;
  Info: PVSFixedFileInfo;
begin
  Result := False;
  AVersion := '';
  Ignored := 0;
  InfoSize := GetFileVersionInfoSizeW(PWideChar(AFileName), Ignored);
  if InfoSize = 0 then
    Exit;

  GetMem(Buffer, InfoSize);
  try
    if not GetFileVersionInfoW(PWideChar(AFileName), 0, InfoSize, Buffer) then
      Exit;
    Value := nil;
    ValueSize := 0;
    if not VerQueryValueW(Buffer, '\', Value, ValueSize) then
      Exit;
    if (Value = nil) or (ValueSize < SizeOf(TVSFixedFileInfo)) then
      Exit;

    Info := PVSFixedFileInfo(Value);
    AVersion := Format('%d.%d.%d.%d', [
      Info^.dwFileVersionMS shr 16, Info^.dwFileVersionMS and $FFFF,
      Info^.dwFileVersionLS shr 16, Info^.dwFileVersionLS and $FFFF]);
    Result := True;
  finally
    FreeMem(Buffer);
  end;
end;

function ExecutableFileName: UnicodeString;
const
  MaxLongPath = 32768;
var
  Len: DWORD;
begin
  Result := '';
  SetLength(Result, MaxLongPath);
  Len := GetModuleFileNameW(0, PWideChar(Result), MaxLongPath);
  SetLength(Result, Len);
end;
{$ELSE}
function TryGetFileVersion(const AFileName: UnicodeString; out AVersion: string): Boolean;
var
  Info: TVersionInfo;
  Version: TFileProductVersion;
begin
  AVersion := '';
  Result := False;
  // Só o próprio executável, cujos recursos já estão carregados
  if (AFileName <> ExecutableFileName) or
    (FindResource(HInstance, MakeIntResource(1), RT_VERSION) = 0) then
    Exit;
  Info := TVersionInfo.Create;
  try
    Info.Load(HInstance);
    Version := Info.FixedInfo.FileVersion;
    AVersion := Format('%d.%d.%d.%d', [Version[0], Version[1], Version[2], Version[3]]);
    Result := True;
  finally
    Info.Free;
  end;
end;

function ExecutableFileName: UnicodeString;
begin
  Result := UnicodeString(ParamStr(0));
end;
{$ENDIF}

end.
