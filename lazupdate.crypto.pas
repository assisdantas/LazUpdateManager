{ LazUpdateManager
  Copyright (C) 2026 Assis Dantas
  SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception

  Software livre, sem nenhuma garantia. Ver LICENSE e LICENSE-EXCEPTION. }

unit LazUpdate.Crypto;

{$mode objfpc}{$H+}

{ SHA-256 e assinatura ECDSA P-256.

  O SHA-256 é portátil. A assinatura usa a API de criptografia do Windows e, nas
  demais plataformas, a OpenSSL do sistema, carregada no primeiro uso.

  Formatos, sempre em Base64: chave pública = X e Y (64 bytes); chave
  privada = X, Y e D (96 bytes); assinatura = R e S (64 bytes). }

interface

uses
  Classes, SysUtils;

type
  EUpdateCrypto = class(Exception);
  TSHA256Digest = array[0..31] of Byte;

{ Calcula o hash da posição atual até o fim do fluxo. }
function SHA256Stream(AStream: TStream): TSHA256Digest;
function SHA256Text(const AText: RawByteString): TSHA256Digest;
function DigestToHex(const ADigest: TSHA256Digest): string;
{ Aceita exatamente 64 dígitos hexadecimais. }
function IsSHA256Hex(const AText: string): Boolean;

{ Devolve False se a assinatura não corresponder. Gera exceção se a chave
  pública for inválida. }
function VerifySignature(const AContent: RawByteString;
  const ASignature, APublicKey: string): Boolean;
function SignContent(const AContent: RawByteString; const APrivateKey: string): string;
procedure GenerateKeyPair(out APublicKey, APrivateKey: string);
function PublicKeyOf(const APrivateKey: string): string;

implementation

uses
  {$IFNDEF WINDOWS}ctypes, dynlibs,{$ENDIF} base64;

resourcestring
  SBadPublicKey = 'Chave pública inválida.';
  SBadPrivateKey = 'Chave privada inválida.';
  {$IFDEF WINDOWS}
  SCryptoError = 'Falha na criptografia do sistema (erro %.8x).';
  {$ELSE}
  SCryptoError = 'Falha na criptografia do sistema.';
  SNoLibrary = 'A biblioteca libcrypto (OpenSSL 1.1 ou 3) não foi encontrada.';
  {$ENDIF}

{ SHA-256 (FIPS 180-4) }

{$PUSH}{$Q-}{$R-}
type
  TSHA256State = array[0..7] of LongWord;

const
  InitialState: TSHA256State = (
    $6A09E667, $BB67AE85, $3C6EF372, $A54FF53A, $510E527F, $9B05688C, $1F83D9AB, $5BE0CD19);
  RoundConstants: array[0..63] of LongWord = (
    $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5, $3956C25B, $59F111F1, $923F82A4, $AB1C5ED5,
    $D807AA98, $12835B01, $243185BE, $550C7DC3, $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174,
    $E49B69C1, $EFBE4786, $0FC19DC6, $240CA1CC, $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA,
    $983E5152, $A831C66D, $B00327C8, $BF597FC7, $C6E00BF3, $D5A79147, $06CA6351, $14292967,
    $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13, $650A7354, $766A0ABB, $81C2C92E, $92722C85,
    $A2BFE8A1, $A81A664B, $C24B8B70, $C76C51A3, $D192E819, $D6990624, $F40E3585, $106AA070,
    $19A4C116, $1E376C08, $2748774C, $34B0BCB5, $391C0CB3, $4ED8AA4A, $5B9CCA4F, $682E6FF3,
    $748F82EE, $78A5636F, $84C87814, $8CC70208, $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2);

procedure ProcessBlock(var AState: TSHA256State; ABlock: PByte);
var
  W: array[0..63] of LongWord;
  S: TSHA256State;
  I: Integer;
  T1, T2: LongWord;
begin
  for I := 0 to 15 do
    W[I] := (LongWord(ABlock[I * 4]) shl 24) or (LongWord(ABlock[I * 4 + 1]) shl 16) or
      (LongWord(ABlock[I * 4 + 2]) shl 8) or ABlock[I * 4 + 3];
  for I := 16 to 63 do
    W[I] := W[I - 16] + W[I - 7] +
      (RorDWord(W[I - 15], 7) xor RorDWord(W[I - 15], 18) xor (W[I - 15] shr 3)) +
      (RorDWord(W[I - 2], 17) xor RorDWord(W[I - 2], 19) xor (W[I - 2] shr 10));

  S := AState;
  for I := 0 to 63 do
  begin
    T1 := S[7] + (RorDWord(S[4], 6) xor RorDWord(S[4], 11) xor RorDWord(S[4], 25)) +
      ((S[4] and S[5]) xor (not S[4] and S[6])) + RoundConstants[I] + W[I];
    T2 := (RorDWord(S[0], 2) xor RorDWord(S[0], 13) xor RorDWord(S[0], 22)) +
      ((S[0] and S[1]) xor (S[0] and S[2]) xor (S[1] and S[2]));
    S[7] := S[6];
    S[6] := S[5];
    S[5] := S[4];
    S[4] := S[3] + T1;
    S[3] := S[2];
    S[2] := S[1];
    S[1] := S[0];
    S[0] := T1 + T2;
  end;
  for I := 0 to 7 do
    AState[I] := AState[I] + S[I];
end;

function SHA256Stream(AStream: TStream): TSHA256Digest;
const
  BlockSize = 64;
  LengthOffset = 56;
var
  State: TSHA256State;
  Buffer: array[0..65535] of Byte;
  Tail: array[0..127] of Byte;
  Filled, Count, Offset, Rest, TailSize, I: Integer;
  Total: QWord;
begin
  State := InitialState;
  Total := 0;
  Buffer[0] := 0;
  repeat
    // Completa o bloco de leitura: só o último pode ser parcial
    Filled := 0;
    repeat
      Count := AStream.Read(Buffer[Filled], SizeOf(Buffer) - Filled);
      if Count > 0 then
        Inc(Filled, Count);
    until (Count <= 0) or (Filled = SizeOf(Buffer));
    Total := Total + QWord(Filled);
    Offset := 0;
    while Filled - Offset >= BlockSize do
    begin
      ProcessBlock(State, @Buffer[Offset]);
      Inc(Offset, BlockSize);
    end;
  until Filled < SizeOf(Buffer);

  Tail[0] := 0;
  FillChar(Tail, SizeOf(Tail), 0);
  Rest := Filled - Offset;
  if Rest > 0 then
    Move(Buffer[Offset], Tail[0], Rest);
  Tail[Rest] := $80;
  if Rest < LengthOffset then
    TailSize := BlockSize
  else
    TailSize := 2 * BlockSize;
  Total := Total * 8;
  for I := 0 to 7 do
    Tail[TailSize - 1 - I] := Byte(Total shr (8 * I));
  ProcessBlock(State, @Tail[0]);
  if TailSize > BlockSize then
    ProcessBlock(State, @Tail[BlockSize]);

  for I := 0 to High(Result) do
    Result[I] := Byte(State[I div 4] shr (24 - 8 * (I mod 4)));
end;
{$POP}

function SHA256Text(const AText: RawByteString): TSHA256Digest;
var
  Stream: TMemoryStream;
begin
  Stream := TMemoryStream.Create;
  try
    if AText <> '' then
      Stream.WriteBuffer(AText[1], Length(AText));
    Stream.Position := 0;
    Result := SHA256Stream(Stream);
  finally
    Stream.Free;
  end;
end;

function DigestToHex(const ADigest: TSHA256Digest): string;
var
  I: Integer;
begin
  Result := '';
  for I := Low(ADigest) to High(ADigest) do
    Result := Result + LowerCase(IntToHex(ADigest[I], 2));
end;

function IsSHA256Hex(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := Length(AText) = 2 * SizeOf(TSHA256Digest);
  for I := 1 to Length(AText) do
    if not (AText[I] in ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
end;

{ ECDSA P-256 }

const
  CoordinateSize = 32;
  PublicKeySize = 2 * CoordinateSize;
  PrivateKeySize = 3 * CoordinateSize;
  SignatureSize = 2 * CoordinateSize;

function DecodeExact(const AText: string; ASize: Integer; out AData: RawByteString): Boolean;
begin
  AData := '';
  try
    AData := DecodeStringBase64(Trim(AText), True);
  except
    on E: Exception do
      Exit(False);
  end;
  Result := Length(AData) = ASize;
end;

function PublicKeyOf(const APrivateKey: string): string;
var
  Data: RawByteString;
begin
  if not DecodeExact(APrivateKey, PrivateKeySize, Data) then
    raise EUpdateCrypto.Create(SBadPrivateKey);
  Result := EncodeStringBase64(Copy(Data, 1, PublicKeySize));
end;

{$IFDEF WINDOWS}
const
  BCryptDll = 'bcrypt.dll';
  AlgorithmP256: PWideChar = 'ECDSA_P256';
  PublicBlob: PWideChar = 'ECCPUBLICBLOB';
  PrivateBlob: PWideChar = 'ECCPRIVATEBLOB';
  PublicMagic = $31534345;
  PrivateMagic = $32534345;
  KeyBits = 256;
  STATUS_SUCCESS = 0;

type
  TKeyBlob = packed record
    Magic: LongWord;
    KeySize: LongWord;
    Data: array[0..PrivateKeySize - 1] of Byte;
  end;

function BCryptOpenAlgorithmProvider(out Algorithm: Pointer; Id, Provider: PWideChar;
  Flags: LongWord): LongInt; stdcall; external BCryptDll;
function BCryptCloseAlgorithmProvider(Algorithm: Pointer; Flags: LongWord): LongInt;
  stdcall; external BCryptDll;
function BCryptGenerateKeyPair(Algorithm: Pointer; out Key: Pointer;
  Bits, Flags: LongWord): LongInt; stdcall; external BCryptDll;
function BCryptFinalizeKeyPair(Key: Pointer; Flags: LongWord): LongInt;
  stdcall; external BCryptDll;
function BCryptImportKeyPair(Algorithm, ImportKey: Pointer; BlobType: PWideChar;
  out Key: Pointer; Input: Pointer; InputSize, Flags: LongWord): LongInt;
  stdcall; external BCryptDll;
function BCryptExportKey(Key, ExportKey: Pointer; BlobType: PWideChar; Output: Pointer;
  OutputSize: LongWord; out ResultSize: LongWord; Flags: LongWord): LongInt;
  stdcall; external BCryptDll;
function BCryptDestroyKey(Key: Pointer): LongInt; stdcall; external BCryptDll;
function BCryptSignHash(Key, Padding, Input: Pointer; InputSize: LongWord; Output: Pointer;
  OutputSize: LongWord; out ResultSize: LongWord; Flags: LongWord): LongInt;
  stdcall; external BCryptDll;
function BCryptVerifySignature(Key, Padding, Hash: Pointer; HashSize: LongWord;
  Signature: Pointer; SignatureLength, Flags: LongWord): LongInt;
  stdcall; external BCryptDll;

procedure Check(AStatus: LongInt);
begin
  if AStatus <> STATUS_SUCCESS then
    raise EUpdateCrypto.CreateFmt(SCryptoError, [LongWord(AStatus)]);
end;

function OpenP256: Pointer;
begin
  Check(BCryptOpenAlgorithmProvider(Result, AlgorithmP256, nil, 0));
end;

{ Devolve nil se a chave não for um ponto válido da curva. }
function ImportKey(AAlgorithm: Pointer; const AData: RawByteString): Pointer;
var
  Blob: TKeyBlob;
  BlobType: PWideChar;
begin
  Blob.KeySize := CoordinateSize;
  if Length(AData) = PrivateKeySize then
  begin
    Blob.Magic := PrivateMagic;
    BlobType := PrivateBlob;
  end
  else
  begin
    Blob.Magic := PublicMagic;
    BlobType := PublicBlob;
  end;
  Move(AData[1], Blob.Data[0], Length(AData));
  Result := nil;
  if BCryptImportKeyPair(AAlgorithm, nil, BlobType, Result, @Blob,
    SizeOf(Blob.Magic) + SizeOf(Blob.KeySize) + Length(AData), 0) <> STATUS_SUCCESS then
    Result := nil;
  FillChar(Blob, SizeOf(Blob), 0);
end;

function VerifySignature(const AContent: RawByteString;
  const ASignature, APublicKey: string): Boolean;
var
  KeyData, Signature: RawByteString;
  Algorithm, Key: Pointer;
  Digest: TSHA256Digest;
begin
  if not DecodeExact(APublicKey, PublicKeySize, KeyData) then
    raise EUpdateCrypto.Create(SBadPublicKey);
  if not DecodeExact(ASignature, SignatureSize, Signature) then
    Exit(False);
  Digest := SHA256Text(AContent);

  Key := nil;
  Algorithm := OpenP256;
  try
    Key := ImportKey(Algorithm, KeyData);
    if Key = nil then
      raise EUpdateCrypto.Create(SBadPublicKey);
    Result := BCryptVerifySignature(Key, nil, @Digest, SizeOf(Digest),
      @Signature[1], Length(Signature), 0) = STATUS_SUCCESS;
  finally
    if Key <> nil then
      BCryptDestroyKey(Key);
    BCryptCloseAlgorithmProvider(Algorithm, 0);
  end;
end;

function SignContent(const AContent: RawByteString; const APrivateKey: string): string;
var
  KeyData, Signature: RawByteString;
  Algorithm, Key: Pointer;
  Digest: TSHA256Digest;
  Size: LongWord;
begin
  if not DecodeExact(APrivateKey, PrivateKeySize, KeyData) then
    raise EUpdateCrypto.Create(SBadPrivateKey);
  Digest := SHA256Text(AContent);
  Signature := '';
  SetLength(Signature, SignatureSize);

  Key := nil;
  Algorithm := OpenP256;
  try
    Key := ImportKey(Algorithm, KeyData);
    if Key = nil then
      raise EUpdateCrypto.Create(SBadPrivateKey);
    Check(BCryptSignHash(Key, nil, @Digest, SizeOf(Digest),
      @Signature[1], SignatureSize, Size, 0));
  finally
    if Key <> nil then
      BCryptDestroyKey(Key);
    BCryptCloseAlgorithmProvider(Algorithm, 0);
  end;
  Result := EncodeStringBase64(Signature);
end;

procedure GenerateKeyPair(out APublicKey, APrivateKey: string);
var
  Algorithm, Key: Pointer;
  Blob: TKeyBlob;
  Size: LongWord;
  Data: RawByteString;
begin
  Key := nil;
  Algorithm := OpenP256;
  try
    Check(BCryptGenerateKeyPair(Algorithm, Key, KeyBits, 0));
    Check(BCryptFinalizeKeyPair(Key, 0));
    Check(BCryptExportKey(Key, nil, PrivateBlob, @Blob, SizeOf(Blob), Size, 0));
  finally
    if Key <> nil then
      BCryptDestroyKey(Key);
    BCryptCloseAlgorithmProvider(Algorithm, 0);
  end;
  SetString(Data, PAnsiChar(@Blob.Data[0]), PrivateKeySize);
  APrivateKey := EncodeStringBase64(Data);
  APublicKey := PublicKeyOf(APrivateKey);
end;
{$ELSE}
const
  {$IFDEF DARWIN}
  LibraryNames: array[0..1] of string = ('libcrypto.3.dylib', 'libcrypto.1.1.dylib');
  {$ELSE}
  LibraryNames: array[0..1] of string = ('libcrypto.so.3', 'libcrypto.so.1.1');
  {$ENDIF}
  CurveP256 = 415; // NID_X9_62_prime256v1
  UncompressedPoint = 4;

var
  LibraryLock: TRTLCriticalSection;
  LibraryReady: Boolean;

  EC_KEY_new_by_curve_name: function(Curve: cint): Pointer; cdecl;
  EC_KEY_free: procedure(Key: Pointer); cdecl;
  EC_KEY_set_public_key_affine_coordinates: function(Key, X, Y: Pointer): cint; cdecl;
  EC_KEY_set_private_key: function(Key, Value: Pointer): cint; cdecl;
  EC_KEY_check_key: function(Key: Pointer): cint; cdecl;
  EC_KEY_generate_key: function(Key: Pointer): cint; cdecl;
  EC_KEY_get0_group: function(Key: Pointer): Pointer; cdecl;
  EC_KEY_get0_public_key: function(Key: Pointer): Pointer; cdecl;
  EC_KEY_get0_private_key: function(Key: Pointer): Pointer; cdecl;
  EC_POINT_point2oct: function(Group, Point: Pointer; Form: cint; Output: PByte;
    Size: csize_t; Context: Pointer): csize_t; cdecl;
  ECDSA_do_sign: function(Digest: PByte; Size: cint; Key: Pointer): Pointer; cdecl;
  ECDSA_do_verify: function(Digest: PByte; Size: cint; Signature, Key: Pointer): cint; cdecl;
  ECDSA_SIG_new: function: Pointer; cdecl;
  ECDSA_SIG_free: procedure(Signature: Pointer); cdecl;
  ECDSA_SIG_get0: procedure(Signature: Pointer; R, S: PPointer); cdecl;
  ECDSA_SIG_set0: function(Signature, R, S: Pointer): cint; cdecl;
  BN_bin2bn: function(Data: PByte; Size: cint; Target: Pointer): Pointer; cdecl;
  BN_bn2binpad: function(Number: Pointer; Output: PByte; Size: cint): cint; cdecl;
  BN_clear_free: procedure(Number: Pointer); cdecl;
  ERR_clear_error: procedure; cdecl;

procedure Check(ACondition: Boolean);
begin
  if not ACondition then
    raise EUpdateCrypto.Create(SCryptoError);
end;

{ A biblioteca nunca é descarregada: outras partes da aplicação podem usá-la. }
procedure LoadOpenSSL;
var
  Handle: TLibHandle;

  function Find(const AName: string): Pointer;
  begin
    Result := GetProcedureAddress(Handle, AName);
    if Result = nil then
      raise EUpdateCrypto.Create(SNoLibrary);
  end;

var
  I: Integer;
begin
  EnterCriticalSection(LibraryLock);
  try
    if LibraryReady then
      Exit;
    Handle := NilHandle;
    for I := Low(LibraryNames) to High(LibraryNames) do
      if Handle = NilHandle then
        Handle := LoadLibrary(LibraryNames[I]);
    if Handle = NilHandle then
      raise EUpdateCrypto.Create(SNoLibrary);
    Pointer(EC_KEY_new_by_curve_name) := Find('EC_KEY_new_by_curve_name');
    Pointer(EC_KEY_free) := Find('EC_KEY_free');
    Pointer(EC_KEY_set_public_key_affine_coordinates) :=
      Find('EC_KEY_set_public_key_affine_coordinates');
    Pointer(EC_KEY_set_private_key) := Find('EC_KEY_set_private_key');
    Pointer(EC_KEY_check_key) := Find('EC_KEY_check_key');
    Pointer(EC_KEY_generate_key) := Find('EC_KEY_generate_key');
    Pointer(EC_KEY_get0_group) := Find('EC_KEY_get0_group');
    Pointer(EC_KEY_get0_public_key) := Find('EC_KEY_get0_public_key');
    Pointer(EC_KEY_get0_private_key) := Find('EC_KEY_get0_private_key');
    Pointer(EC_POINT_point2oct) := Find('EC_POINT_point2oct');
    Pointer(ECDSA_do_sign) := Find('ECDSA_do_sign');
    Pointer(ECDSA_do_verify) := Find('ECDSA_do_verify');
    Pointer(ECDSA_SIG_new) := Find('ECDSA_SIG_new');
    Pointer(ECDSA_SIG_free) := Find('ECDSA_SIG_free');
    Pointer(ECDSA_SIG_get0) := Find('ECDSA_SIG_get0');
    Pointer(ECDSA_SIG_set0) := Find('ECDSA_SIG_set0');
    Pointer(BN_bin2bn) := Find('BN_bin2bn');
    Pointer(BN_bn2binpad) := Find('BN_bn2binpad');
    Pointer(BN_clear_free) := Find('BN_clear_free');
    Pointer(ERR_clear_error) := Find('ERR_clear_error');
    LibraryReady := True;
  finally
    LeaveCriticalSection(LibraryLock);
  end;
end;

function NewKey: Pointer;
begin
  LoadOpenSSL;
  Result := EC_KEY_new_by_curve_name(CurveP256);
  Check(Result <> nil);
end;

{ Lê a coordenada de índice AIndex. }
function NumberAt(const AData: RawByteString; AIndex: Integer): Pointer;
begin
  Result := BN_bin2bn(@AData[AIndex * CoordinateSize + 1], CoordinateSize, nil);
  Check(Result <> nil);
end;

{ Devolve nil se a chave não for um ponto válido da curva. }
function ImportKey(const AData: RawByteString): Pointer;
var
  X, Y, D: Pointer;
  Valid: Boolean;
begin
  X := nil;
  Y := nil;
  D := nil;
  Valid := False;
  Result := NewKey;
  try
    X := NumberAt(AData, 0);
    Y := NumberAt(AData, 1);
    Valid := EC_KEY_set_public_key_affine_coordinates(Result, X, Y) = 1;
    if Valid and (Length(AData) = PrivateKeySize) then
    begin
      D := NumberAt(AData, 2);
      Valid := (EC_KEY_set_private_key(Result, D) = 1) and (EC_KEY_check_key(Result) = 1);
    end;
  finally
    BN_clear_free(X); // aceita nil
    BN_clear_free(Y);
    BN_clear_free(D);
    if not Valid then
    begin
      EC_KEY_free(Result);
      Result := nil;
      ERR_clear_error();
    end;
  end;
end;

function VerifySignature(const AContent: RawByteString;
  const ASignature, APublicKey: string): Boolean;
var
  KeyData, SignatureData: RawByteString;
  Key, Signature, R, S: Pointer;
  Digest: TSHA256Digest;
begin
  if not DecodeExact(APublicKey, PublicKeySize, KeyData) then
    raise EUpdateCrypto.Create(SBadPublicKey);
  if not DecodeExact(ASignature, SignatureSize, SignatureData) then
    Exit(False);
  Digest := SHA256Text(AContent);

  Key := ImportKey(KeyData);
  if Key = nil then
    raise EUpdateCrypto.Create(SBadPublicKey);
  Signature := nil;
  try
    Signature := ECDSA_SIG_new();
    Check(Signature <> nil);
    R := NumberAt(SignatureData, 0);
    S := NumberAt(SignatureData, 1);
    Check(ECDSA_SIG_set0(Signature, R, S) = 1); // passa a ser dona de R e S
    // 1: válida; 0: inválida; -1: erro
    Result := ECDSA_do_verify(@Digest, SizeOf(Digest), Signature, Key) = 1;
  finally
    ECDSA_SIG_free(Signature); // aceita nil
    EC_KEY_free(Key);
    ERR_clear_error();
  end;
end;

function SignContent(const AContent: RawByteString; const APrivateKey: string): string;
var
  KeyData, Data: RawByteString;
  Key, Signature, R, S: Pointer;
  Digest: TSHA256Digest;
begin
  if not DecodeExact(APrivateKey, PrivateKeySize, KeyData) then
    raise EUpdateCrypto.Create(SBadPrivateKey);
  Digest := SHA256Text(AContent);
  Data := '';
  SetLength(Data, SignatureSize);

  Key := ImportKey(KeyData);
  if Key = nil then
    raise EUpdateCrypto.Create(SBadPrivateKey);
  Signature := nil;
  try
    Signature := ECDSA_do_sign(@Digest, SizeOf(Digest), Key);
    Check(Signature <> nil);
    ECDSA_SIG_get0(Signature, @R, @S);
    Check(BN_bn2binpad(R, @Data[1], CoordinateSize) = CoordinateSize);
    Check(BN_bn2binpad(S, @Data[CoordinateSize + 1], CoordinateSize) = CoordinateSize);
  finally
    ECDSA_SIG_free(Signature);
    EC_KEY_free(Key);
  end;
  Result := EncodeStringBase64(Data);
end;

procedure GenerateKeyPair(out APublicKey, APrivateKey: string);
var
  Key: Pointer;
  Point: array[0..PublicKeySize] of Byte; // prefixo, X e Y
  Data: RawByteString;
begin
  Data := '';
  SetLength(Data, PrivateKeySize);
  Key := NewKey;
  try
    Check(EC_KEY_generate_key(Key) = 1);
    Check(EC_POINT_point2oct(EC_KEY_get0_group(Key), EC_KEY_get0_public_key(Key),
      UncompressedPoint, @Point, SizeOf(Point), nil) = SizeOf(Point));
    Move(Point[1], Data[1], PublicKeySize);
    Check(BN_bn2binpad(EC_KEY_get0_private_key(Key), @Data[PublicKeySize + 1],
      CoordinateSize) = CoordinateSize);
  finally
    EC_KEY_free(Key);
  end;
  APrivateKey := EncodeStringBase64(Data);
  APublicKey := PublicKeyOf(APrivateKey);
end;

initialization
  InitCriticalSection(LibraryLock);

finalization
  DoneCriticalSection(LibraryLock);
{$ENDIF}

end.
