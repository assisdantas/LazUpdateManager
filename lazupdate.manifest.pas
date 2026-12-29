{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Manifest;

{$mode objfpc}{$H+}

{ Leitura e validação do manifesto de atualização, em JSON. }

interface

uses
  SysUtils;

const
  SignatureSuffix = '.sig';
  MaxManifestSize = 65536;

type
  EUpdateManifest = class(Exception);

  TUpdateManifest = record
    Version: string;        // obrigatório
    DownloadURL: string;    // obrigatório
    SHA256: string;         // obrigatório
    Application: string;
    MinimumVersion: string;
    ReleaseDate: string;
    FileName: string;
    ChangeLogURL: string;
    Mandatory: Boolean;
  end;

{ Gera EUpdateManifest se o conteúdo for inválido. Campos desconhecidos são
  ignorados, para permitir a evolução do formato. }
function ParseManifest(const AText: RawByteString): TUpdateManifest;

{ Nome simples, sem caminho, válido em Windows e Linux. }
function IsSafeFileName(const AName: string): Boolean;

{ Sem assinatura, só HTTPS protege o manifesto. O próprio computador é aceito
  por HTTP, para desenvolvimento. }
function IsTrustedManifestURL(const AURL: string): Boolean;

{ Endereço da assinatura: o do manifesto, com ".sig" antes dos parâmetros. }
function SignatureURL(const AManifestURL: string): string;

implementation

uses
  fpjson, jsonparser, LazUpdate.Version, LazUpdate.Crypto;

const
  SupportedFormat = 1;

resourcestring
  SInvalidJSON = 'Manifesto inválido: o conteúdo não é um objeto JSON.';
  SMissingField = 'Manifesto inválido: falta o campo "%s".';
  SInvalidField = 'Manifesto inválido: valor incorreto no campo "%s".';
  SNewerFormat = 'O formato do manifesto é mais novo que o suportado.';

function IsHttpURL(const AURL: string): Boolean;
var
  I: Integer;
  Lower: string;
begin
  Lower := LowerCase(AURL);
  Result := ((Pos('http://', Lower) = 1) and (Length(AURL) > 7)) or
    ((Pos('https://', Lower) = 1) and (Length(AURL) > 8));
  for I := 1 to Length(AURL) do
    if AURL[I] <= ' ' then
      Exit(False);
end;

function IsTrustedManifestURL(const AURL: string): Boolean;

  function IsHost(const APrefix: string): Boolean;
  begin
    Result := (Copy(LowerCase(AURL), 1, Length(APrefix)) = APrefix) and
      (Length(AURL) > Length(APrefix)) and
      (AURL[Length(APrefix) + 1] in [':', '/']);
  end;

begin
  Result := Pos('https://', LowerCase(AURL)) = 1;
  // "@" permitiria http://localhost:x@outro-servidor/
  if not Result and (Pos('@', AURL) = 0) then
    Result := IsHost('http://127.0.0.1') or IsHost('http://localhost');
end;

function SignatureURL(const AManifestURL: string): string;
var
  Position: Integer;
begin
  Position := Pos('?', AManifestURL);
  if Position = 0 then
    Position := Length(AManifestURL) + 1;
  Result := Copy(AManifestURL, 1, Position - 1) + SignatureSuffix +
    Copy(AManifestURL, Position, MaxInt);
end;

function IsSafeFileName(const AName: string): Boolean;
const
  MaxLength = 200;
  Devices: array[0..3] of string = ('CON', 'PRN', 'AUX', 'NUL');
var
  Base: string;
  I: Integer;
begin
  Result := False;
  if (AName = '') or (Length(AName) > MaxLength) then
    Exit;
  if AName[Length(AName)] in ['.', ' '] then
    Exit;
  for I := 1 to Length(AName) do
    if AName[I] in [#0..#31, '<', '>', ':', '"', '/', '\', '|', '?', '*'] then
      Exit;

  // O Windows reserva estes nomes com qualquer extensão
  Base := UpperCase(AName);
  if Pos('.', Base) > 0 then
    SetLength(Base, Pos('.', Base) - 1);
  Base := TrimRight(Base);
  for I := Low(Devices) to High(Devices) do
    if Base = Devices[I] then
      Exit;
  if (Length(Base) = 4) and (Base[4] in ['0'..'9']) and
    ((Copy(Base, 1, 3) = 'COM') or (Copy(Base, 1, 3) = 'LPT')) then
    Exit;
  Result := True;
end;

{ O analisador é recursivo: níveis demais esgotariam a pilha. }
function IsTooNested(const AText: RawByteString): Boolean;
const
  MaxOpenings = 500;
var
  I, Openings: Integer;
begin
  Openings := 0;
  for I := 1 to Length(AText) do
    if AText[I] in ['[', '{'] then
      Inc(Openings);
  Result := Openings > MaxOpenings;
end;

function ParseManifest(const AText: RawByteString): TUpdateManifest;
var
  Data: TJSONData;
  Root: TJSONObject;

  function ReadText(const AName: string; ARequired: Boolean): string;
  var
    Field: TJSONData;
  begin
    Result := '';
    Field := Root.Find(AName);
    if Field = nil then
    begin
      if ARequired then
        raise EUpdateManifest.CreateFmt(SMissingField, [AName]);
      Exit;
    end;
    if Field.JSONType <> jtString then
      raise EUpdateManifest.CreateFmt(SInvalidField, [AName]);
    Result := Field.AsString;
    if ARequired and (Result = '') then
      raise EUpdateManifest.CreateFmt(SMissingField, [AName]);
  end;

  procedure Require(ACondition: Boolean; const AName: string);
  begin
    if not ACondition then
      raise EUpdateManifest.CreateFmt(SInvalidField, [AName]);
  end;

  procedure CheckFormat;
  var
    Field: TJSONData;
  begin
    Field := Root.Find('manifest_version');
    if Field = nil then
      Exit;
    Require(Field is TJSONIntegerNumber, 'manifest_version');
    Require(Field.AsInteger >= 1, 'manifest_version');
    if Field.AsInteger > SupportedFormat then
      raise EUpdateManifest.Create(SNewerFormat);
  end;

var
  Number: TVersionNumber;
  Field: TJSONData;
begin
  Result := Default(TUpdateManifest);
  if IsTooNested(AText) then
    raise EUpdateManifest.Create(SInvalidJSON);
  Data := nil;
  try
    try
      Data := GetJSON(AText, True);
    except
      on E: Exception do
        raise EUpdateManifest.Create(SInvalidJSON);
    end;
    if not (Data is TJSONObject) then
      raise EUpdateManifest.Create(SInvalidJSON);
    Root := TJSONObject(Data);

    CheckFormat;
    Result.Version := ReadText('version', True);
    Require(TryParseVersion(Result.Version, Number), 'version');
    Result.DownloadURL := ReadText('download_url', True);
    Require(IsHttpURL(Result.DownloadURL), 'download_url');
    Result.SHA256 := LowerCase(ReadText('sha256', True));
    Require(IsSHA256Hex(Result.SHA256), 'sha256');

    Result.Application := ReadText('application', False);
    Result.ReleaseDate := ReadText('release_date', False);
    Result.MinimumVersion := ReadText('minimum_version', False);
    Require((Result.MinimumVersion = '') or
      TryParseVersion(Result.MinimumVersion, Number), 'minimum_version');
    Result.FileName := ReadText('file_name', False);
    Require((Result.FileName = '') or IsSafeFileName(Result.FileName), 'file_name');
    Result.ChangeLogURL := ReadText('changelog_url', False);
    Require((Result.ChangeLogURL = '') or IsHttpURL(Result.ChangeLogURL), 'changelog_url');

    Field := Root.Find('mandatory');
    if Field <> nil then
    begin
      Require(Field.JSONType = jtBoolean, 'mandatory');
      Result.Mandatory := Field.AsBoolean;
    end;
  finally
    Data.Free;
  end;
end;

end.
