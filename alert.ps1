# 뽐뿌 휴대폰포럼 RSS에서 조건에 맞는 글을 텔레그램으로 보냅니다. (GitHub Actions용)
# 토큰이 없으면 전송하지 않고 결과만 출력합니다.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$minComments = 10   # 댓글이 이 개수 이상이거나
$minVotes    = 5    # 추천이 이 개수 이상이면 알림

$rssUrl   = 'https://www.ppomppu.co.kr/rss.php?id=phone'
$sentPath = Join-Path $PSScriptRoot 'sent.txt'
$token    = $env:TELEGRAM_TOKEN
$chatId   = $env:TELEGRAM_CHAT_ID

$response = $null
foreach ($attempt in 1..3) {
    try { $response = Invoke-WebRequest $rssUrl -UseBasicParsing -TimeoutSec 20; break }
    catch {
        Write-Host "RSS 접속 실패 ($attempt/3): $($_.Exception.Message)"
        if ($attempt -eq 3) { throw }
        Start-Sleep -Seconds 5
    }
}
$xml = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())

$posts = @(foreach ($item in [regex]::Matches($xml, '(?s)<item>.*?</item>')) {
    # hits = [댓글|조회|추천|비추천]
    $hits  = [regex]::Match($item.Value, '<hits>\s*\[(\d+)\|(\d+)\|(\d+)\|(\d+)\]')
    $id    = [regex]::Match($item.Value, '<link>[^<]*[;&?]no=(\d+)').Groups[1].Value
    $title = [regex]::Match($item.Value, '(?s)<title>(.*?)</title>').Groups[1].Value -replace '^<!\[CDATA\[|\]\]>$', ''
    if (-not $hits.Success -or -not $id) { continue }
    [pscustomobject]@{
        Id = $id; Title = [Net.WebUtility]::HtmlDecode($title).Trim()
        Comments = [int]$hits.Groups[1].Value; Votes = [int]$hits.Groups[3].Value
    }
})
if ($posts.Count -eq 0) { throw 'RSS에서 글을 찾지 못했습니다. 형식이 바뀌었을 수 있습니다.' }

$matched = @($posts | Where-Object { $_.Comments -ge $minComments -or $_.Votes -ge $minVotes })
Write-Host "글 $($posts.Count)개 확인, 조건에 맞는 글 $($matched.Count)개"

$sent = @()
if (Test-Path $sentPath) { $sent = @(Get-Content $sentPath | Where-Object { $_ }) }

foreach ($post in $matched) {
    if ($sent -contains $post.Id) { continue }
    $text = "$($post.Title)`n댓글 $($post.Comments) · 추천 $($post.Votes)`nhttps://www.ppomppu.co.kr/zboard/view.php?id=phone&no=$($post.Id)"
    if (-not $token -or -not $chatId) { Write-Host "[전송 안 함: 토큰 없음] $text"; continue }
    $body = [Text.Encoding]::UTF8.GetBytes((@{ chat_id = $chatId; text = $text } | ConvertTo-Json))
    [void](Invoke-RestMethod "https://api.telegram.org/bot$token/sendMessage" -Method Post -Body $body -ContentType 'application/json; charset=utf-8' -TimeoutSec 20)
    $sent += $post.Id
    $sent | Select-Object -Last 500 | Set-Content $sentPath -Encoding ascii
    Write-Host "전송: $($post.Id)"
}
