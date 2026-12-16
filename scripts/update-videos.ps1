# 유나 유튜브 채널의 영상 목록을 모아 videos.json 으로 저장합니다.
# GitHub Actions 에서 하루 한 번 자동 실행됩니다 (.github/workflows/update-followers.yml).
#  - YOUTUBE_API_KEY 가 있으면: 공식 API로 채널의 모든 공개 영상을 가져오고, 퍼가기(임베드) 불가·예정 라이브는 제외
#  - 없으면: 채널 RSS 로 최근 영상(채널당 최대 15개)만 가져옴
#  - 각 영상에 short(쇼츠 여부)를 표시해 사이트에서 롱폼/숏폼 줄로 나눔
#  - 어떤 채널을 못 읽으면 그 채널은 직전 목록을 그대로 유지

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$root = Split-Path $PSScriptRoot -Parent
$configPath = Join-Path $root "channels.json"
$outPath = Join-Path $root "videos.json"
$maxPerChannel = 200   # 채널당 최대 영상 수
$maxEach = 150         # 사이트에 넣을 롱폼·숏폼 각각의 최대 영상 수 (최신순)

$headers = @{ "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Safari/537.36" }
function Get-Text([string]$url) {
  $r = Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing -TimeoutSec 30
  $ms = New-Object System.IO.MemoryStream
  $r.RawContentStream.Position = 0
  $r.RawContentStream.CopyTo($ms)
  return [Text.Encoding]::UTF8.GetString($ms.ToArray())
}

$key = $env:YOUTUBE_API_KEY
$useApi = -not [string]::IsNullOrWhiteSpace($key)

# 쇼츠 여부: youtube.com/shorts/ID 가 그대로 열리면(200) 쇼츠, 일반 영상 주소로 넘어가면(3xx) 롱폼
function Test-Short([string]$id) {
  try {
    $r = Invoke-WebRequest -Uri "https://www.youtube.com/shorts/$id" -Method Head -Headers $headers -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 15 -ErrorAction Stop
    return ([int]$r.StatusCode -eq 200)
  } catch {
    $code = 0
    try { $code = [int]$_.Exception.Response.StatusCode } catch {}
    if ($code -ge 300 -and $code -lt 400) { return $false }
    return $true  # 확인이 안 되면 3분 이하 영상은 쇼츠로 봄
  }
}

function Get-ChannelVideosApi([string]$channelId) {
  $playlist = "UU" + $channelId.Substring(2)  # 채널의 '업로드' 재생목록
  $items = @()
  $token = ""
  do {
    $u = "https://www.googleapis.com/youtube/v3/playlistItems?part=snippet,contentDetails&maxResults=50&playlistId=$playlist&key=$key"
    if ($token) { $u += "&pageToken=$token" }
    $j = Get-Text $u | ConvertFrom-Json
    foreach ($it in $j.items) {
      $items += [pscustomobject]@{ id = $it.contentDetails.videoId; title = $it.snippet.title; publishedAt = $it.contentDetails.videoPublishedAt }
    }
    $token = $j.nextPageToken
  } while ($token -and $items.Count -lt $maxPerChannel)

  # 공개 + 퍼가기 허용 + 예정 라이브 아님 만 남김, 3분 이하는 쇼츠 후보
  $ok = @{}
  $shortCand = @{}
  for ($i = 0; $i -lt $items.Count; $i += 50) {
    $ids = ($items[$i..([Math]::Min($i + 49, $items.Count - 1))] | ForEach-Object { $_.id }) -join ","
    $v = Get-Text "https://www.googleapis.com/youtube/v3/videos?part=status,snippet,contentDetails&id=$ids&key=$key" | ConvertFrom-Json
    foreach ($it in $v.items) {
      if ($it.status.privacyStatus -eq "public" -and $it.status.embeddable -and $it.snippet.liveBroadcastContent -ne "upcoming") {
        $ok[$it.id] = $true
        $sec = 0
        try { $sec = [Xml.XmlConvert]::ToTimeSpan($it.contentDetails.duration).TotalSeconds } catch {}
        if ($sec -gt 0 -and $sec -le 180) { $shortCand[$it.id] = $true }
      }
    }
  }
  $result = @($items | Where-Object { $ok.ContainsKey($_.id) -and $_.publishedAt })
  foreach ($r in $result) { $r | Add-Member -NotePropertyName short -NotePropertyValue ($shortCand.ContainsKey($r.id) -and (Test-Short $r.id)) }
  return $result
}

function Get-ChannelVideosRss([string]$channelId) {
  [xml]$x = Get-Text "https://www.youtube.com/feeds/videos.xml?channel_id=$channelId"
  return @(@($x.feed.entry) | Where-Object { $_ } | ForEach-Object {
    [pscustomobject]@{ id = $_.videoId; title = $_.title; publishedAt = $_.published; short = ([string]$_.link.href -like "*/shorts/*") }
  })
}

$config = Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$channels = @()
foreach ($c in @($config.videoChannels)) { if ($c.youtube) { $channels += [pscustomobject]@{ name = $c.name; youtube = $c.youtube } } }
foreach ($c in @($config.creators)) { if ($c.youtube) { $channels += [pscustomobject]@{ name = $c.name; youtube = $c.youtube } } }

$prev = @()
if (Test-Path $outPath) { $prev = @((Get-Content $outPath -Raw -Encoding UTF8 | ConvertFrom-Json).videos) }

Write-Host ("방식: {0}" -f $(if ($useApi) { "YouTube API (전체 영상)" } else { "RSS (채널당 최근 15개)" }))
$all = @()
$failures = 0
foreach ($ch in $channels) {
  try {
    $vids = @(if ($useApi) { Get-ChannelVideosApi $ch.youtube } else { Get-ChannelVideosRss $ch.youtube })
    foreach ($v in $vids) { $all += [pscustomobject]@{ id = $v.id; title = $v.title; channel = $ch.name; short = [bool]$v.short; publishedAt = ([DateTime]$v.publishedAt).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") } }
    Write-Host ("OK   {0}: {1}개" -f $ch.name, $vids.Count)
  } catch {
    $failures++
    $old = @($prev | Where-Object { $_.channel -eq $ch.name })
    $all += $old
    Write-Host ("FAIL {0}: {1} (이전 {2}개 유지)" -f $ch.name, $_.Exception.Message, $old.Count)
  }
}

# 중복 제거 → 최신순 → 최대 개수
$seen = @{}
$sorted = @($all | Sort-Object { [DateTime]$_.publishedAt } -Descending | Where-Object {
  if ($seen.ContainsKey($_.id)) { $false } else { $seen[$_.id] = $true; $true }
})
# 롱폼·숏폼 각각 최신순 최대 개수
$longs = @($sorted | Where-Object { -not $_.short } | Select-Object -First $maxEach)
$shorts = @($sorted | Where-Object { $_.short } | Select-Object -First $maxEach)
$videos = @($longs) + @($shorts) | Sort-Object { [DateTime]$_.publishedAt } -Descending
$videos = @($videos)

$out = [ordered]@{
  updatedAt = [DateTime]::UtcNow.AddHours(9).ToString("yyyy-MM-ddTHH:mm:ss+09:00")
  source    = $(if ($useApi) { "api" } else { "rss" })
  videos    = $videos
}
[IO.File]::WriteAllText($outPath, ($out | ConvertTo-Json -Depth 4) + "`n", (New-Object Text.UTF8Encoding $false))
Write-Host ("영상 {0}개 저장 (롱폼 {1} · 숏폼 {2}), 실패 {3}건" -f $videos.Count, $longs.Count, $shorts.Count, $failures)
