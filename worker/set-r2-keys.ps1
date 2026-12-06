# Stores the upload Worker's two R2 keys, starting from one R2 API token.
#
# When you create an R2 API token, Cloudflare shows three values. This script needs only the
# first one, the "Token value". It works out the two S3 keys from it, as Cloudflare documents:
#   Access Key ID     = the token's id (asked from Cloudflare's API)
#   Secret Access Key = the SHA-256 hash of the token value
# Then it stores both as secrets of the upload Worker (indic-r2-uploader).
# It prints only the key lengths, never the keys.
#
# Run it from the repository folder:
#   powershell -ExecutionPolicy Bypass -File worker\set-r2-keys.ps1

$ErrorActionPreference = 'Stop'
$accountId = '87256286deb6e10572aa17c93be7999c'   # Cloudflare account ID (not secret)

$secure = Read-Host 'Paste the Token value and press Enter (it stays hidden)' -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try { $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr).Trim() }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }

if (-not $token) { throw 'Nothing was pasted. Nothing was changed.' }
if ($token -match '^[0-9a-fA-F]{32}$' -or $token -match '^[0-9a-fA-F]{64}$') {
  throw 'That looks like the Access Key ID or the Secret Access Key. Copy the Token value (the first one) instead. Nothing was changed.'
}

# Ask Cloudflare for the token's id. Account tokens and user tokens are checked at different
# addresses. curl.exe is used because Invoke-RestMethod can hang on Windows PowerShell 5.1; the
# token goes in a temporary header file (deleted straight after), never on a command line.
$info = $null
$hdr = Join-Path $env:TEMP ("cfh-" + [guid]::NewGuid().ToString() + '.txt')
try {
  Set-Content -Path $hdr -Value "Authorization: Bearer $token" -Encoding Ascii
  foreach ($url in @("https://api.cloudflare.com/client/v4/accounts/$accountId/tokens/verify",
                     'https://api.cloudflare.com/client/v4/user/tokens/verify')) {
    $raw = & curl.exe -s --max-time 20 -H "@$hdr" $url
    if ($LASTEXITCODE -ne 0 -or -not $raw) { continue }
    $reply = ($raw -join "`n") | ConvertFrom-Json
    if ($reply.success -and $reply.result.status -eq 'active') { $info = $reply.result; break }
  }
} finally {
  Remove-Item -Path $hdr -Force -ErrorAction SilentlyContinue
}
if (-not $info) { throw 'Cloudflare did not accept this token. Check that you copied the Token value. Nothing was changed.' }

$accessKeyId = [string]$info.id
$sha = [Security.Cryptography.SHA256]::Create()
$secretKey = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($token)) | ForEach-Object { $_.ToString('x2') })

if ($accessKeyId -notmatch '^[0-9a-f]{32}$') { throw "Unexpected token id ($($accessKeyId.Length) characters). Nothing was changed." }
Write-Host "Access Key ID:     $($accessKeyId.Length) characters (expected 32)"
Write-Host "Secret Access Key: $($secretKey.Length) characters (expected 64)"

# Store both in one go. The temporary file is deleted straight after.
$tmp = Join-Path $env:TEMP ("r2keys-" + [guid]::NewGuid().ToString() + '.json')
try {
  @{ R2_ACCESS_KEY_ID = $accessKeyId; R2_SECRET_ACCESS_KEY = $secretKey } |
    ConvertTo-Json -Compress | Set-Content -Path $tmp -Encoding Ascii
  Push-Location $PSScriptRoot   # worker/, so Wrangler uses worker/wrangler.jsonc
  try {
    & npx.cmd wrangler secret bulk $tmp
    if ($LASTEXITCODE -ne 0) { throw 'Wrangler could not store the keys.' }
    Write-Host ''
    Write-Host 'Secrets the upload Worker now has (names only):'
    & npx.cmd wrangler secret list | Select-String -Pattern '"name"'
  } finally { Pop-Location }
} finally {
  Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host 'Done: both keys are stored in the upload Worker. Try Save Draft again.'
