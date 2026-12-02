# Reggaetime - move as fotos de dentro do data\noticias.json para arquivos em img\n\
# (o Cloudflare gratis nao aceita arquivo acima de 25 MB; com as fotos fora, o JSON fica leve)
param([string]$Root = (Get-Location).Path)

$ErrorActionPreference = 'Stop'
# Garante que o Cloudflare NAO tente publicar a pasta .git (o historico passou de 25 MB e quebrava o deploy)
$ign = Join-Path $Root '.assetsignore'
$raw = ''
if (Test-Path -LiteralPath $ign) { $raw = [System.IO.File]::ReadAllText($ign) }
$linhas = @($raw -split "`r?`n" | ForEach-Object { $_.Trim() })
$faltam = @('.git', '.github', '*.zip', '*.ps1', 'node_modules', 'backup') | Where-Object { $linhas -notcontains $_ }
if ($faltam.Count -gt 0) {
  $prefixo = ''
  if ($raw.Length -gt 0 -and -not $raw.EndsWith("`n")) { $prefixo = "`r`n" }
  [System.IO.File]::AppendAllText($ign, $prefixo + (($faltam) -join "`r`n") + "`r`n")
  Write-Host ('  .assetsignore atualizado: ' + ($faltam -join ', '))
}

$jsonPath = Join-Path $Root 'data\noticias.json'
$dirImg   = Join-Path $Root 'img\n'

if (-not (Test-Path -LiteralPath $jsonPath)) {
  Write-Host '  noticias.json nao encontrado em data\ - nada a otimizar.'
  exit 0
}

$utf8   = New-Object System.Text.UTF8Encoding($false)
$antes  = (Get-Item -LiteralPath $jsonPath).Length
$texto  = [System.IO.File]::ReadAllText($jsonPath, $utf8)

if (-not (Test-Path -LiteralPath $dirImg)) { New-Item -ItemType Directory -Force -Path $dirImg | Out-Null }

$sha   = [System.Security.Cryptography.SHA1]::Create()
$stats = @{ achadas = 0; novas = 0; erros = 0 }
$padrao = 'data:image/(jpeg|jpg|png|webp|gif);base64,([A-Za-z0-9+/=\\]{2000,})'

$avaliador = [System.Text.RegularExpressions.MatchEvaluator]{
  param($m)
  $stats.achadas++
  try {
    $tipo  = $m.Groups[1].Value.ToLower()
    $b64   = $m.Groups[2].Value.Replace('\/', '/')
    $bytes = [Convert]::FromBase64String($b64)
    $hash  = ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLower().Substring(0, 16)
    $ext   = if ($tipo -eq 'jpeg') { 'jpg' } else { $tipo }
    $nome  = "$hash.$ext"
    $dest  = Join-Path $dirImg $nome
    if (-not (Test-Path -LiteralPath $dest)) {
      [System.IO.File]::WriteAllBytes($dest, $bytes)
      $stats.novas++
    }
    return "/img/n/$nome"
  } catch {
    $stats.erros++
    return $m.Value
  }
}

$novo = [regex]::Replace($texto, $padrao, $avaliador)

if ($stats.achadas -eq 0) {
  Write-Host ('  JSON ja esta otimizado (' + [math]::Round($antes / 1MB, 2) + ' MB).')
  exit 0
}

# garante que o JSON continua valido antes de gravar
try { $null = ConvertFrom-Json -InputObject $novo }
catch {
  Write-Host '  ERRO: o JSON ficaria invalido. Nada foi alterado.'
  exit 2
}

[System.IO.File]::WriteAllText($jsonPath, $novo, $utf8)
$depois = (Get-Item -LiteralPath $jsonPath).Length

Write-Host ('  Fotos movidas: ' + ($stats.achadas - $stats.erros) + ' (novas: ' + $stats.novas + ')')
Write-Host ('  noticias.json: ' + [math]::Round($antes / 1MB, 2) + ' MB -> ' + [math]::Round($depois / 1MB, 2) + ' MB')
if ($stats.erros -gt 0) { Write-Host ('  Atencao: ' + $stats.erros + ' imagem(ns) nao puderam ser convertidas.') }

if ($depois -gt 24MB) {
  Write-Host '  ERRO: o JSON ainda passa de 24 MB. Nao envie.'
  exit 3
}
exit 0
