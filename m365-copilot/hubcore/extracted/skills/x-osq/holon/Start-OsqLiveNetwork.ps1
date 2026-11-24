#Requires -Version 5.1
<#
.SYNOPSIS
    Native Windows PowerShell 5.1 / .NET C# Live Network Server (HTTP + SSE) for x_OSQ (:8900).

.DESCRIPTION
    Serves x_OSQ.html and maintains a connected multi-user live channel over HTTP + Server-Sent Events (SSE)
    backed by two synchronized data tiers:
      1. Relationally Static Data: Data/hub/osq_relational_store.json (+ mirror)
      2. Shared Temp Data: Data/hub/temp/osq_live_temp.json

.PARAMETER Port
    TCP loopback port to listen on (default: 8900, matching hub_workspace.json osqEngine).

.PARAMETER Background
    Launch in a detached background PowerShell process and wait for /health.

.PARAMETER Stop
    Stop the running background server process on -Port.

.PARAMETER SelfTest
    Run automated multi-user HTTP/state/conflict verification against the running server.

.PARAMETER ServeForeground
    Internal flag used by -Background to run the server loop in the foreground.
#>
[CmdletBinding()]
param(
    [int]$Port = 8900,
    [string]$HostIp = '127.0.0.1',
    [string]$HtmlPath = '',
    [string]$CrmHtmlPath = '',
    [string]$RelationalPath = '',
    [string]$MirrorRelationalPath = '',
    [string]$TempPath = '',
    [switch]$Background,
    [switch]$Stop,
    [switch]$SelfTest,
    [switch]$ServeForeground
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$OsqRoot   = Split-Path -Parent $ScriptDir
$VsCodeMainDefault = 'C:\Users\9004530\OneDrive - HD Supply, Inc\Documents\VS Code\VS-Code-main'

if (-not $HtmlPath) {
    $candidate1 = Join-Path $OsqRoot 'x_OSQ.html'
    $candidate2 = Join-Path $VsCodeMainDefault 'Loadopoly-Portal\x_OSQ.html'
    $HtmlPath = if (Test-Path $candidate1) { $candidate1 } else { $candidate2 }
}
if (-not $CrmHtmlPath) {
    $crm1 = Join-Path $OsqRoot 'x_CRM.html'
    $crm2 = Join-Path $VsCodeMainDefault 'PROD\x_CRM.html'
    $crm3 = Join-Path $VsCodeMainDefault 'Loadopoly-Portal\x_CRM.html'
    $CrmHtmlPath = if (Test-Path $crm1) { $crm1 } elseif (Test-Path $crm2) { $crm2 } else { $crm3 }
}
if (-not $RelationalPath) {
    $candidate = Join-Path $VsCodeMainDefault 'Data\hub\osq_relational_store.json'
    if (Test-Path $candidate) { $RelationalPath = $candidate } else { $RelationalPath = Join-Path $OsqRoot 'out\osq_relational_store.json' }
}
if (-not $MirrorRelationalPath) {
    $MirrorRelationalPath = Join-Path $OsqRoot 'out\osq_relational_store.json'
}
if (-not $TempPath) {
    $candidate = Join-Path $VsCodeMainDefault 'Data\hub\temp\osq_live_temp.json'
    if (Test-Path (Split-Path -Parent $candidate)) { $TempPath = $candidate } else { $TempPath = Join-Path $OsqRoot 'out\osq_live_temp.json' }
}

$LogDir  = Join-Path $OsqRoot 'out\logs'
$PidFile = Join-Path $LogDir "osq_live_${Port}.pid"
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force -Path $LogDir | Out-Null }

function Stop-OsqDaemon {
    param([int]$TargetPort, [string]$TargetPidFile)
    $stopped = $false
    if (Test-Path $TargetPidFile) {
        $pidText = (Get-Content $TargetPidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($pidText -match '^\d+$') {
            $proc = Get-Process -Id ([int]$pidText) -ErrorAction SilentlyContinue
            if ($proc) {
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                Write-Host "[STOP] Stopped x_OSQ Live Network server PID $($proc.Id)" -ForegroundColor Yellow
                $stopped = $true
            }
        }
        Remove-Item $TargetPidFile -Force -ErrorAction SilentlyContinue
    }
    $conns = Get-NetTCPConnection -LocalPort $TargetPort -State Listen -ErrorAction SilentlyContinue
    if ($conns) {
        foreach ($c in $conns) {
            if ($c.OwningProcess -gt 0) {
                Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue
                Write-Host "[STOP] Freed port $TargetPort (PID $($c.OwningProcess))" -ForegroundColor Yellow
                $stopped = $true
            }
        }
    }
    if (-not $stopped) {
        Write-Host "[INFO] No x_OSQ Live Network server was running on port $TargetPort." -ForegroundColor Gray
    }
}

if ($Stop) {
    Stop-OsqDaemon -TargetPort $Port -TargetPidFile $PidFile
    exit 0
}

if ($Background) {
    $existing = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Host "[INFO] Port $Port already listening (PID $($existing[0].OwningProcess)). Checking /health..." -ForegroundColor Cyan
        try {
            $h = Invoke-RestMethod -Uri "http://${HostIp}:${Port}/health" -TimeoutSec 2
            if ($h.status -eq 'ok') {
                Write-Host "[PASS] x_OSQ Live Network server already healthy on http://${HostIp}:${Port}" -ForegroundColor Green
                exit 0
            }
        } catch {}
        Stop-OsqDaemon -TargetPort $Port -TargetPidFile $PidFile
    }

    $scriptPath = $MyInvocation.MyCommand.Path
    $argList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scriptPath`"",
        '-Port', $Port,
        '-HostIp', "`"$HostIp`"",
        '-HtmlPath', "`"$HtmlPath`"",
        '-CrmHtmlPath', "`"$CrmHtmlPath`"",
        '-RelationalPath', "`"$RelationalPath`"",
        '-MirrorRelationalPath', "`"$MirrorRelationalPath`"",
        '-TempPath', "`"$TempPath`"",
        '-ServeForeground'
    )
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden -PassThru
    $proc.Id | Out-File -FilePath $PidFile -Encoding ascii -Force

    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 350
        try {
            $res = Invoke-RestMethod -Uri "http://${HostIp}:${Port}/health" -TimeoutSec 2 -ErrorAction Stop
            if ($res.status -eq 'ok') { $ready = $true; break }
        } catch {}
    }
    if (-not $ready) {
        throw "Timed out waiting for x_OSQ Live Network server on http://${HostIp}:${Port}/health"
    }
    Write-Host "[PASS] x_OSQ Live Network running in background PID $($proc.Id) on http://${HostIp}:${Port}" -ForegroundColor Green
    if (-not $SelfTest) { exit 0 }
}

if ($SelfTest) {
    Write-Host "`nRunning Multi-User Live Network Verification Self-Test against http://${HostIp}:${Port}..." -ForegroundColor Cyan
    $base = "http://${HostIp}:${Port}"

    $h = Invoke-RestMethod -Uri "$base/health" -Method Get
    if ($h.status -ne 'ok') { throw "Health check failed" }
    Write-Host ("  [PASS] /health ok (rev={0}, tempRev={1})" -f $h.revision, $h.tempRevision) -ForegroundColor Green

    $st = Invoke-RestMethod -Uri "$base/api/v1/osq/state" -Method Get
    if (-not $st.ok -or -not $st.relational.items) { throw "State missing relational items" }
    Write-Host ("  [PASS] /api/v1/osq/state loaded ({0} items, {1} quotes, {2} opportunities, {3} shards)" -f `
        $st.relational.items.Count, $st.relational.quotes.Count, $st.relational.opportunities.Count, $st.relational.marketplaceShards.Count) -ForegroundColor Green

    # User A session heartbeat + lock acquire
    $null = Invoke-RestMethod -Uri "$base/api/v1/osq/temp" -Method Post -ContentType 'application/json' -Body (@{
        action = 'session.heartbeat'
        payload = @{ sessionId = 'SES-TEST-A'; userId = 'CustomerROF'; persona = 'Customer (ROF Portal)'; activeTab = 'tab-customer-portal'; focusedEntity = 'ROF-DEMO-001' }
    } | ConvertTo-Json -Depth 5)

    $lockA = Invoke-RestMethod -Uri "$base/api/v1/osq/temp" -Method Post -ContentType 'application/json' -Body (@{
        action = 'lock.acquire'
        payload = @{ entityKey = 'ROF-DEMO-001'; sessionId = 'SES-TEST-A'; userId = 'CustomerROF'; persona = 'Customer (ROF Portal)'; lockAction = 'Editing ROF draft' }
    } | ConvertTo-Json -Depth 5)
    Write-Host "  [PASS] User A acquired soft lock on ROF-DEMO-001" -ForegroundColor Green

    # User B lock conflict expected (409)
    $conflictCaught = $false
    try {
        $null = Invoke-RestMethod -Uri "$base/api/v1/osq/temp" -Method Post -ContentType 'application/json' -Body (@{
            action = 'lock.acquire'
            payload = @{ entityKey = 'ROF-DEMO-001'; sessionId = 'SES-TEST-B'; userId = 'SellerRSR'; persona = 'RSR / Seller'; lockAction = 'Editing ROF price' }
        } | ConvertTo-Json -Depth 5)
    } catch {
        if ($_.Exception.Response.StatusCode.value__ -eq 409) { $conflictCaught = $true }
    }
    if (-not $conflictCaught) { throw "Expected HTTP 409 conflict when User B tried to lock ROF-DEMO-001 held by User A" }
    Write-Host "  [PASS] Collaborative lock conflict enforcement (HTTP 409) verified for User B" -ForegroundColor Green

    # Release User A lock
    $null = Invoke-RestMethod -Uri "$base/api/v1/osq/temp" -Method Post -ContentType 'application/json' -Body (@{
        action = 'lock.release'
        payload = @{ entityKey = 'ROF-DEMO-001'; sessionId = 'SES-TEST-A' }
    } | ConvertTo-Json -Depth 5)
    Write-Host "  [PASS] Soft lock released cleanly" -ForegroundColor Green

    # Test CPQ-1 Closed account guard (should return 400 Bad Request)
    $closedBlocked = $false
    try {
        $null = Invoke-RestMethod -Uri "$base/api/v1/osq/mutate" -Method Post -ContentType 'application/json' -Body (@{
            action = 'opportunity.create'
            actor = 'SellerRSR'
            persona = 'RSR / Seller'
            payload = @{ accountId = 'ACC-CLOSED-99'; name = 'Blocked Opp' }
        } | ConvertTo-Json -Depth 5)
    } catch {
        if ($_.Exception.Response.StatusCode.value__ -eq 400) { $closedBlocked = $true }
    }
    if (-not $closedBlocked) { throw "Expected HTTP 400 when creating opportunity on Closed account ACC-CLOSED-99" }
    Write-Host "  [PASS] Relational CPQ-1 Closed Account rule enforced (HTTP 400)" -ForegroundColor Green

    Write-Host "All Multi-User Network Server checks passed.`n" -ForegroundColor Green
    if (-not $ServeForeground) { exit 0 }
}

# -----------------------------------------------------------------------------
# Foreground Server Mode: Compile Embedded C# Multi-Threaded HTTP + SSE Engine
# -----------------------------------------------------------------------------
$CSharpSource = @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace OsqLiveNetwork
{
    public class SseClient
    {
        public TcpClient Client;
        public NetworkStream Stream;
        public object WriteLock = new object();
        public bool Alive = true;
    }

    public class Server
    {
        private readonly string _host;
        private readonly int _port;
        private readonly string _htmlPath;
        private readonly string _crmHtmlPath;
        private readonly string _relPath;
        private readonly string _mirrorPath;
        private readonly string _tempPath;

        private readonly object _stateLock = new object();
        private readonly object _sseLock = new object();
        private readonly List<SseClient> _sseClients = new List<SseClient>();
        private Dictionary<string, object> _relational;
        private Dictionary<string, object> _temp;
        private volatile bool _running = true;

        private const int SessionTtlSeconds = 45;
        private const int LockTtlSeconds = 120;

        public Server(string host, int port, string htmlPath, string relPath, string mirrorPath, string tempPath)
            : this(host, port, htmlPath, "", relPath, mirrorPath, tempPath)
        {
        }

        public Server(string host, int port, string htmlPath, string crmHtmlPath, string relPath, string mirrorPath, string tempPath)
        {
            _host = host;
            _port = port;
            _htmlPath = htmlPath;
            _crmHtmlPath = crmHtmlPath ?? "";
            _relPath = relPath;
            _mirrorPath = mirrorPath;
            _tempPath = tempPath;
            LoadOrInit();
        }

        private JavaScriptSerializer NewSerializer()
        {
            var ser = new JavaScriptSerializer();
            ser.MaxJsonLength = int.MaxValue;
            ser.RecursionLimit = 256;
            return ser;
        }

        private static string UtcNowIso()
        {
            return DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ");
        }

        private static long NowEpoch()
        {
            return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds;
        }

        private static string Sha256Hex(string input)
        {
            using (var sha = SHA256.Create())
            {
                byte[] hash = sha.ComputeHash(Encoding.UTF8.GetBytes(input ?? ""));
                var sb = new StringBuilder(hash.Length * 2);
                foreach (byte b in hash) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }

        private void AtomicWrite(string path, Dictionary<string, object> data)
        {
            if (string.IsNullOrEmpty(path)) return;
            string dir = Path.GetDirectoryName(path);
            if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
            string json = NewSerializer().Serialize(data);
            string tmp = path + "." + Guid.NewGuid().ToString("N").Substring(0, 6) + ".tmp";
            File.WriteAllText(tmp, json + Environment.NewLine, new UTF8Encoding(false));
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        private void LoadOrInit()
        {
            lock (_stateLock)
            {
                var ser = NewSerializer();
                if (File.Exists(_relPath))
                {
                    _relational = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(_relPath, new UTF8Encoding(false)));
                }
                else
                {
                    _relational = new Dictionary<string, object>
                    {
                        { "schemaVersion", "osq.relational.static/v2" },
                        { "revision", 1 },
                        { "updatedAt", UtcNowIso() },
                        { "accounts", new ArrayList() },
                        { "opportunities", new ArrayList() },
                        { "budgets", new ArrayList() },
                        { "items", new ArrayList() },
                        { "quotes", new ArrayList() },
                        { "floorplans", new ArrayList() },
                        { "forecastBatch", new Dictionary<string, object>() },
                        { "marketplaceShards", new ArrayList() },
                        { "connectors", new ArrayList() },
                        { "changes", new ArrayList() },
                        { "snapshots", new ArrayList() },
                        { "events", new ArrayList() }
                    };
                    AtomicWrite(_relPath, _relational);
                }

                if (File.Exists(_tempPath))
                {
                    _temp = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(_tempPath, new UTF8Encoding(false)));
                }
                else
                {
                    _temp = new Dictionary<string, object>
                    {
                        { "schemaVersion", "osq.shared.temp/v2" },
                        { "revision", 1 },
                        { "updatedAt", UtcNowIso() },
                        { "activeSessions", new ArrayList() },
                        { "entityLocks", new ArrayList() },
                        { "sharedDrafts", new Dictionary<string, object>() },
                        { "whatIfScratch", new Dictionary<string, object>() },
                        { "liveChatFeed", new ArrayList() }
                    };
                    AtomicWrite(_tempPath, _temp);
                }
                EnsureHeuristicsConfig();
                if (!_relational.ContainsKey("lastHeuristicsEvaluation") || _relational["lastHeuristicsEvaluation"] == null)
                {
                    EvaluateHeuristicsOrder(null);
                }
            }
        }

        private Dictionary<string, object> DefaultHeuristicsNetworkListEntry(string dc, string name, bool fab, int util, string[] spokes, string cutTime, int transitDays)
        {
            return new Dictionary<string, object>
            {
                { "kittingDc", dc },
                { "name", name },
                { "fabShop", fab },
                { "laborUtilPct", util },
                { "spokes", new ArrayList(spokes) },
                { "linehaulCutTime", cutTime },
                { "transitDays", transitDays }
            };
        }

        private Dictionary<string, object> EnsureHeuristicsConfig()
        {
            var hc = EnsureDict(_relational, "heuristicsConfig");
            if (string.IsNullOrEmpty(GetStr(hc, "activePreset"))) hc["activePreset"] = "RENOPLUS_CONSOLIDATION_NORTH_STAR";
            if (string.IsNullOrEmpty(GetStr(hc, "updatedAt"))) hc["updatedAt"] = UtcNowIso();
            if (string.IsNullOrEmpty(GetStr(hc, "updatedBy"))) hc["updatedBy"] = "Snehal Patel";

            var sla = EnsureDict(hc, "slaAndTiming");
            if (!sla.ContainsKey("immediateCheckHorizonDays")) sla["immediateCheckHorizonDays"] = 10;
            if (!sla.ContainsKey("scheduledRecheckLeadDays")) sla["scheduledRecheckLeadDays"] = 6;
            if (!sla.ContainsKey("standardKittingLeadDays")) sla["standardKittingLeadDays"] = 5;
            if (!sla.ContainsKey("linehaulTransitSlaDays")) sla["linehaulTransitSlaDays"] = 2;
            if (!sla.ContainsKey("inTransitAgingAlertHours")) sla["inTransitAgingAlertHours"] = 48;
            if (!sla.ContainsKey("governanceDecisionSlaDays")) sla["governanceDecisionSlaDays"] = 30;
            if (!sla.ContainsKey("mulesoftReservationHorizonDays")) sla["mulesoftReservationHorizonDays"] = 30;
            if (!sla.ContainsKey("creditHoldAutoShiftRdd")) sla["creditHoldAutoShiftRdd"] = true;
            if (!sla.ContainsKey("holdPeeledLinesToRdd")) sla["holdPeeledLinesToRdd"] = true;

            var org = EnsureDict(hc, "organizationAndMigration");
            if (string.IsNullOrEmpty(GetStr(org, "defaultOrgProfile"))) org["defaultOrgProfile"] = "MULTIFAMILY_RENO";
            if (string.IsNullOrEmpty(GetStr(org, "salesAreaRouting"))) org["salesAreaRouting"] = "SALES_AREA_20_UNIFIED";
            if (!org.ContainsKey("autoClearLegacyDefaultPlant")) org["autoClearLegacyDefaultPlant"] = true;
            if (!org.ContainsKey("enforceShippingPointTaxCheck")) org["enforceShippingPointTaxCheck"] = true;
            if (!org.ContainsKey("hospitalityCoordinatedFutureMonthOnly")) org["hospitalityCoordinatedFutureMonthOnly"] = true;
            if (!org.ContainsKey("requirePlantStatusRL")) org["requirePlantStatusRL"] = true;
            if (!org.ContainsKey("excludeOpportunityConditionInBy")) org["excludeOpportunityConditionInBy"] = true;

            var ful = EnsureDict(hc, "fulfillmentAndKitting");
            if (string.IsNullOrEmpty(GetStr(ful, "defaultFulfillmentMode"))) ful["defaultFulfillmentMode"] = "RP_KITTED_ZPIR";
            if (string.IsNullOrEmpty(GetStr(ful, "peelOffRoutingMode"))) ful["peelOffRoutingMode"] = "CONSOLIDATE_LINEHAUL_FIRST";
            if (!ful.ContainsKey("expandKitToDcStockedSkus")) ful["expandKitToDcStockedSkus"] = true;
            if (!ful.ContainsKey("trueFloorAtpExclude916AndPastDuePo")) ful["trueFloorAtpExclude916AndPastDuePo"] = true;
            if (!ful.ContainsKey("excludeHazmatFromKit")) ful["excludeHazmatFromKit"] = true;
            if (!ful.ContainsKey("excludeStopReplenishmentBA")) ful["excludeStopReplenishmentBA"] = true;
            if (!ful.ContainsKey("excludeOversizedFragileDoors")) ful["excludeOversizedFragileDoors"] = true;
            if (!ful.ContainsKey("applianceDedicatedPalletRule")) ful["applianceDedicatedPalletRule"] = true;
            if (!ful.ContainsKey("autoStripFactoryDirectZtas")) ful["autoStripFactoryDirectZtas"] = true;
            if (!ful.ContainsKey("requireFabShopForZtnfBlinds")) ful["requireFabShopForZtnfBlinds"] = true;
            if (!ful.ContainsKey("requireSpokeArrivalBeforeRoute")) ful["requireSpokeArrivalBeforeRoute"] = true;
            if (!ful.ContainsKey("enforceSingleDestinationLinehaulPallet")) ful["enforceSingleDestinationLinehaulPallet"] = true;
            if (!ful.ContainsKey("dcLaborCapacityMaxPct")) ful["dcLaborCapacityMaxPct"] = 85;
            if (!ful.ContainsKey("proactiveSplitShipmentAlerts")) ful["proactiveSplitShipmentAlerts"] = true;
            if (!ful.ContainsKey("protectFutureKitsFromTodayShortage")) ful["protectFutureKitsFromTodayShortage"] = true;
            if (!ful.ContainsKey("requireParentQtyDrivesChildren")) ful["requireParentQtyDrivesChildren"] = true;
            if (!ful.ContainsKey("rerunAvailabilityOnQuoteCarryChange")) ful["rerunAvailabilityOnQuoteCarryChange"] = true;
            if (!ful.ContainsKey("requireSaveReopenUnitNumber")) ful["requireSaveReopenUnitNumber"] = true;
            if (!ful.ContainsKey("dailyZstockNegativeReview")) ful["dailyZstockNegativeReview"] = true;
            if (!ful.ContainsKey("outboundPrintDateValidation")) ful["outboundPrintDateValidation"] = true;

            var scb = EnsureDict(hc, "forecastAndScb");
            if (string.IsNullOrEmpty(GetStr(scb, "forecastTimePhasingMode"))) scb["forecastTimePhasingMode"] = "FRONT_LOAD_FIRST_MONDAY";
            if (!scb.ContainsKey("frontLoadDurationDays")) scb["frontLoadDurationDays"] = 7;
            if (!scb.ContainsKey("preventCurrentMonthDoubleCount")) scb["preventCurrentMonthDoubleCount"] = true;
            if (!scb.ContainsKey("scbEoqServiceLevelPct")) scb["scbEoqServiceLevelPct"] = 95.0;
            if (!scb.ContainsKey("scbBullwhipDampingThreshold")) scb["scbBullwhipDampingThreshold"] = 1.25;
            if (!scb.ContainsKey("scbMultiEchelonSafetyStock")) scb["scbMultiEchelonSafetyStock"] = true;
            if (string.IsNullOrEmpty(GetStr(scb, "scbLeadTimeSurvivalQuantile"))) scb["scbLeadTimeSurvivalQuantile"] = "p90";
            if (!scb.ContainsKey("scbQuipuEmaAlpha")) scb["scbQuipuEmaAlpha"] = 0.90;

            var net = EnsureList(hc, "kittingDcNetwork");
            if (net.Count == 0)
            {
                net.Add(DefaultHeuristicsNetworkListEntry("GA02", "Atlanta Kitting Hub", true, 74, new[] { "NC34", "AL04", "FL08" }, "18:00 EST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("TX03", "Dallas Kitting Hub", true, 88, new[] { "TX77", "OK12" }, "17:30 CST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("IL30", "Chicago Kitting Hub", true, 71, new[] { "MN55", "MO18", "OH24" }, "18:00 CST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("NJ22", "New Jersey Kitting Hub", true, 86, new[] { "PA15", "MA07", "MD19" }, "17:00 EST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("CA20", "Southern CA Kitting Hub", true, 78, new[] { "CA42" }, "18:30 PST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("FL14", "Orlando Kitting Hub", true, 69, new[] { "FL08", "FL31" }, "18:00 EST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("WA09", "Seattle Kitting Hub", false, 65, new[] { "OR11" }, "17:30 PST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("AZ17", "Phoenix Kitting Hub", false, 72, new[] { "NV06" }, "18:00 MST", 1));
                net.Add(DefaultHeuristicsNetworkListEntry("CO11", "Denver Kitting Hub", false, 68, new[] { "UT08" }, "17:30 MST", 2));
            }
            return hc;
        }

        private void ApplyHeuristicsPreset(Dictionary<string, object> hc, string presetId)
        {
            var sla = EnsureDict(hc, "slaAndTiming");
            var org = EnsureDict(hc, "organizationAndMigration");
            var ful = EnsureDict(hc, "fulfillmentAndKitting");
            var scb = EnsureDict(hc, "forecastAndScb");
            hc["activePreset"] = presetId;

            if (presetId == "RENOPLUS_CONSOLIDATION_NORTH_STAR")
            {
                sla["immediateCheckHorizonDays"] = 10; sla["scheduledRecheckLeadDays"] = 6; sla["standardKittingLeadDays"] = 5; sla["linehaulTransitSlaDays"] = 2; sla["creditHoldAutoShiftRdd"] = true; sla["holdPeeledLinesToRdd"] = true;
                org["defaultOrgProfile"] = "MULTIFAMILY_RENO"; org["salesAreaRouting"] = "SALES_AREA_20_UNIFIED";
                ful["defaultFulfillmentMode"] = "RP_KITTED_ZPIR"; ful["peelOffRoutingMode"] = "CONSOLIDATE_LINEHAUL_FIRST"; ful["expandKitToDcStockedSkus"] = true; ful["trueFloorAtpExclude916AndPastDuePo"] = true; ful["dcLaborCapacityMaxPct"] = 85;
                scb["forecastTimePhasingMode"] = "FRONT_LOAD_FIRST_MONDAY"; scb["scbEoqServiceLevelPct"] = 95.0; scb["scbLeadTimeSurvivalQuantile"] = "p90";
            }
            else if (presetId == "MULTI_HUB_CAMPUS_LINEHAUL")
            {
                sla["immediateCheckHorizonDays"] = 10; sla["scheduledRecheckLeadDays"] = 6; sla["linehaulTransitSlaDays"] = 2; sla["holdPeeledLinesToRdd"] = true;
                ful["defaultFulfillmentMode"] = "RP_KITTED_ZPIR"; ful["peelOffRoutingMode"] = "CONSOLIDATE_LINEHAUL_FIRST"; ful["expandKitToDcStockedSkus"] = true; ful["requireSpokeArrivalBeforeRoute"] = true; ful["dcLaborCapacityMaxPct"] = 95;
                scb["forecastTimePhasingMode"] = "FRONT_LOAD_FIRST_MONDAY"; scb["scbMultiEchelonSafetyStock"] = true;
            }
            else if (presetId == "PEAK_DC_LABOR_GUARD")
            {
                sla["immediateCheckHorizonDays"] = 10; sla["scheduledRecheckLeadDays"] = 6; sla["holdPeeledLinesToRdd"] = true;
                ful["defaultFulfillmentMode"] = "RP_KITTED_ZPIR"; ful["peelOffRoutingMode"] = "CONSOLIDATE_LINEHAUL_FIRST"; ful["dcLaborCapacityMaxPct"] = 75; ful["expandKitToDcStockedSkus"] = true;
                scb["forecastTimePhasingMode"] = "FRONT_LOAD_FIRST_MONDAY";
            }
            else if (presetId == "HOSPITALITY_COORDINATED_DELIVERY")
            {
                sla["immediateCheckHorizonDays"] = 14; sla["scheduledRecheckLeadDays"] = 7; sla["standardKittingLeadDays"] = 5; sla["creditHoldAutoShiftRdd"] = true; sla["holdPeeledLinesToRdd"] = true;
                org["defaultOrgProfile"] = "HOSPITALITY_COORDINATED"; org["hospitalityCoordinatedFutureMonthOnly"] = true;
                ful["defaultFulfillmentMode"] = "RP_KITTED_ZPIR"; ful["peelOffRoutingMode"] = "CONSOLIDATE_LINEHAUL_FIRST"; ful["dcLaborCapacityMaxPct"] = 90;
                scb["forecastTimePhasingMode"] = "FRONT_LOAD_FIRST_MONDAY"; scb["scbEoqServiceLevelPct"] = 98.0; scb["scbLeadTimeSurvivalQuantile"] = "p95";
            }
            else if (presetId == "WHOLESALE_MRO_FAST_FLEX")
            {
                sla["immediateCheckHorizonDays"] = 5; sla["scheduledRecheckLeadDays"] = 3; sla["standardKittingLeadDays"] = 2; sla["holdPeeledLinesToRdd"] = false;
                org["defaultOrgProfile"] = "WHOLESALE_COMMERCIAL";
                ful["defaultFulfillmentMode"] = "WHOLESALE_MRO"; ful["peelOffRoutingMode"] = "DIRECT_MRO_FLEX"; ful["expandKitToDcStockedSkus"] = false; ful["dcLaborCapacityMaxPct"] = 95;
                scb["forecastTimePhasingMode"] = "WEEKLY_EVEN_SPREAD"; scb["scbEoqServiceLevelPct"] = 95.0; scb["scbLeadTimeSurvivalQuantile"] = "p50";
            }
        }

        private Dictionary<string, object> EvaluateHeuristicsOrder(Dictionary<string, object> opts)
        {
            var hc = EnsureHeuristicsConfig();
            var sla = EnsureDict(hc, "slaAndTiming");
            var org = EnsureDict(hc, "organizationAndMigration");
            var ful = EnsureDict(hc, "fulfillmentAndKitting");
            var scb = EnsureDict(hc, "forecastAndScb");
            var net = EnsureList(hc, "kittingDcNetwork");
            var quotes = EnsureList(_relational, "quotes");
            var items = EnsureList(_relational, "items");
            var accounts = EnsureList(_relational, "accounts");

            string qid = opts != null ? GetStr(opts, "quoteId", GetStr(_relational, "selectedQuoteId", "ROF-DEMO-001")) : GetStr(_relational, "selectedQuoteId", "ROF-DEMO-001");
            var q = FindByKey(quotes, "id", qid);
            if (q == null && quotes.Count > 0) q = quotes[0] as Dictionary<string, object>;
            if (q == null) return new Dictionary<string, object>();
            qid = GetStr(q, "id");
            var acct = FindByKey(accounts, "accountId", GetStr(q, "accountId"));

            string localDc = (opts != null && !string.IsNullOrEmpty(GetStr(opts, "localDc"))) ? GetStr(opts, "localDc").ToUpperInvariant() : GetStr(q, "localDc", acct != null ? GetStr(acct, "defaultLocalDc", "NC34") : "NC34").ToUpperInvariant();
            int orderLeadDays = (opts != null && opts.ContainsKey("orderToRddDays")) ? (int)GetNum(opts, "orderToRddDays", 8) : (int)GetNum(q, "orderToRddDays", 8);
            string delivBlock = (opts != null && opts.ContainsKey("deliveryBlock")) ? GetStr(opts, "deliveryBlock").ToUpperInvariant() : GetStr(q, "deliveryBlock", "ZR").ToUpperInvariant();
            int creditHoldDays = (opts != null && opts.ContainsKey("creditHoldDays")) ? (int)GetNum(opts, "creditHoldDays", 0) : (int)GetNum(q, "creditHoldDays", 0);
            string orgType = (opts != null && !string.IsNullOrEmpty(GetStr(opts, "orgType"))) ? GetStr(opts, "orgType") : GetStr(q, "orgType", GetStr(org, "defaultOrgProfile", "MULTIFAMILY_RENO"));
            string fulfillmentMode = (opts != null && !string.IsNullOrEmpty(GetStr(opts, "fulfillmentType"))) ? GetStr(opts, "fulfillmentType") : GetStr(q, "fulfillmentType", GetStr(ful, "defaultFulfillmentMode", "RP_KITTED_ZPIR"));

            Dictionary<string, object> kitHub = null;
            foreach (object hObj in net)
            {
                var hd = hObj as Dictionary<string, object>;
                if (hd == null) continue;
                if (string.Equals(GetStr(hd, "kittingDc"), localDc, StringComparison.OrdinalIgnoreCase)) { kitHub = hd; break; }
                foreach (object sp in EnsureList(hd, "spokes"))
                {
                    if (string.Equals(Convert.ToString(sp), localDc, StringComparison.OrdinalIgnoreCase)) { kitHub = hd; break; }
                }
                if (kitHub != null) break;
            }
            if (kitHub == null && net.Count > 0) kitHub = net[0] as Dictionary<string, object>;
            string kittingDc = kitHub != null ? GetStr(kitHub, "kittingDc", "GA02") : "GA02";
            string kittingDcName = kitHub != null ? GetStr(kitHub, "name", kittingDc) : kittingDc;
            int kitLaborUtil = kitHub != null ? (int)GetNum(kitHub, "laborUtilPct", 74) : 74;
            bool kitFabShop = kitHub != null && GetBool(kitHub, "fabShop", true);
            int kitTransitDays = kitHub != null ? (int)GetNum(kitHub, "transitDays", 1) : 1;

            int var1Horizon = (int)GetNum(sla, "immediateCheckHorizonDays", 10);
            int var2Recheck = (int)GetNum(sla, "scheduledRecheckLeadDays", 6);
            int stdKitLead = (int)GetNum(sla, "standardKittingLeadDays", 5);
            int maxLinehaulSla = (int)GetNum(sla, "linehaulTransitSlaDays", 2);
            bool autoShiftCredit = GetBool(sla, "creditHoldAutoShiftRdd", true);
            bool holdToRdd = GetBool(sla, "holdPeeledLinesToRdd", true);

            bool trueFloorMode = GetBool(ful, "trueFloorAtpExclude916AndPastDuePo", true);
            bool expandAssort = GetBool(ful, "expandKitToDcStockedSkus", true);
            bool exclHazmat = GetBool(ful, "excludeHazmatFromKit", true);
            bool exclBa = GetBool(ful, "excludeStopReplenishmentBA", true);
            bool exclDoor = GetBool(ful, "excludeOversizedFragileDoors", true);
            bool applPallet = GetBool(ful, "applianceDedicatedPalletRule", true);
            bool stripZtas = GetBool(ful, "autoStripFactoryDirectZtas", true);
            bool reqFabShop = GetBool(ful, "requireFabShopForZtnfBlinds", true);
            int maxLaborCap = (int)GetNum(ful, "dcLaborCapacityMaxPct", 85);
            string peelMode = GetStr(ful, "peelOffRoutingMode", "CONSOLIDATE_LINEHAUL_FIRST");
            bool protectFutureKits = GetBool(ful, "protectFutureKitsFromTodayShortage", true);
            bool dailyZstockRev = GetBool(ful, "dailyZstockNegativeReview", true);
            bool outboundPrintVal = GetBool(ful, "outboundPrintDateValidation", true);

            int remainingAfterCredit = Math.Max(0, orderLeadDays - creditHoldDays);
            int rddShift = (autoShiftCredit && (creditHoldDays > 0 || delivBlock == "ZN") && remainingAfterCredit < stdKitLead) ? (stdKitLead - remainingAfterCredit) : 0;
            int effectiveLead = orderLeadDays + rddShift;
            string checkTimingMode = (orderLeadDays <= var1Horizon)
                ? "IMMEDIATE_ORDER_ENTRY_CHECK (Lead " + orderLeadDays + "d <= Var1 " + var1Horizon + "d)"
                : "BATCH_RECHECK_SCHEDULED_AT_RDD_MINUS_" + var2Recheck + "D (Lead " + orderLeadDays + "d > Var1 " + var1Horizon + "d)";
            string commitStatus = (delivBlock == "ZV" || delivBlock == "ZN")
                ? "NON_COMMITTING (" + delivBlock + " Quote/Credit Block - Inventory Not Held)"
                : (effectiveLead <= stdKitLead ? "HARD_WAVE_RESERVATION (VL01N Outbound Drop Window)" : "SOFT_ALLOCATION (Committed on Order Until VL01N @ RDD-5d)");

            var lineDecisions = new ArrayList();
            var deepMapEvents = new ArrayList();
            int inKitCount = 0, expandedCount = 0, linehaulCount = 0, laborGuardCount = 0, directFlexCount = 0;
            int ztasCount = 0, exclCount = 0, applCount = 0, baCount = 0, batchDefCount = 0, paperRiskCount = 0, alertCount = 0, waitPreserveCount = 0;
            double totalDemand = 0.0, totalSafety = 0.0, totalCvar = 0.0, maxZ = 0.0, sumP90 = 0.0;
            int scbItemN = 0;

            foreach (object lObj in EnsureList(q, "lines"))
            {
                var ln = lObj as Dictionary<string, object>;
                if (ln == null) continue;
                string sku = GetStr(ln, "sku").Trim().ToUpperInvariant();
                var it = FindByKey(items, "sku", sku);
                int qty = (int)Math.Max(1, Math.Round(GetNum(ln, "qty", 1)));
                totalDemand += qty;

                string desc = it != null ? GetStr(it, "description", sku) : sku;
                string cat = it != null ? GetStr(it, "sapItemCategory", "ZTAN") : "ZTAN";
                bool kitElig = it != null && GetBool(it, "kitEligibleFlag", false);
                bool dcStocked = it != null && GetBool(it, "dcStockedFlag", false);
                bool isHazmat = it != null && GetBool(it, "hazmat", false);
                bool isBa = it != null && (GetBool(it, "stopReplenishment", false) || GetStr(it, "plantStatus", "RL") == "BA" || GetStr(it, "status", "Active") == "Discontinued");
                bool isDoor = it != null && GetBool(it, "oversizedOrFragile", false);
                bool isAppl = it != null && GetBool(it, "largeApplianceOrHvac", false);

                var floorMap = it != null ? EnsureDict(it, "floorQohByDc") : new Dictionary<string, object>();
                var commMap = it != null ? EnsureDict(it, "committedQtyByDc") : new Dictionary<string, object>();
                var s916Map = it != null ? EnsureDict(it, "storage916QtyByDc") : new Dictionary<string, object>();
                int floorQoh = (int)GetNum(floorMap, kittingDc, GetNum(it, "qoh", 0));
                int commQty = (int)GetNum(commMap, kittingDc, 0);
                int s916Qty = (int)GetNum(s916Map, kittingDc, 0);
                int pastDuePo = it != null ? (int)GetNum(it, "unreceivedPastDuePoQty", 0) : 0;
                int expRepl = it != null ? (int)GetNum(it, "expectedReplenishmentQty", 0) : 0;
                int replDays = it != null ? (int)GetNum(it, "incomingReplenishmentDays", 7) : 7;
                int zstockNeg = it != null ? (int)GetNum(it, "zstockNegativeQty", 0) : 0;

                int paperAtp = Math.Max(0, floorQoh - commQty + pastDuePo);
                int trueFloor = Math.Max(0, floorQoh - commQty - s916Qty);
                int projectedAvail = trueFloor + expRepl;
                int effectiveAtp = trueFloorMode ? trueFloor : paperAtp;
                if (paperAtp >= qty && trueFloor < qty) paperRiskCount++;

                string spokeDc = localDc;
                int spokeAvail = Math.Max(0, (int)GetNum(floorMap, localDc, 0) - (int)GetNum(commMap, localDc, 0));
                if (spokeAvail < qty)
                {
                    foreach (var kv in floorMap)
                    {
                        if (string.Equals(kv.Key, kittingDc, StringComparison.OrdinalIgnoreCase)) continue;
                        int availOther = Math.Max(0, Convert.ToInt32(kv.Value) - (int)GetNum(commMap, kv.Key, 0));
                        if (availOther > spokeAvail) { spokeAvail = availOther; spokeDc = kv.Key; }
                    }
                }

                var scbM = it != null ? EnsureDict(it, "scbMetrics") : new Dictionary<string, object>();
                int eoqOpt = (int)GetNum(scbM, "eoqOptimalQty", 0);
                int gwSs = (int)GetNum(scbM, "gravesWillemsSafetyStock", 0);
                double p50Lt = GetNum(scbM, "p50LeadDays", GetNum(it, "leadDays", 5));
                double p90Lt = GetNum(scbM, "p90LeadDays", p50Lt + 3);
                double p95Lt = GetNum(scbM, "p95LeadDays", p90Lt + 3);
                double ltZ = Math.Abs(GetNum(scbM, "eoqZScore", 0.0));
                string survQuant = GetStr(scb, "scbLeadTimeSurvivalQuantile", "p90");
                double chosenLt = (survQuant == "p95") ? p95Lt : ((survQuant == "p50") ? p50Lt : p90Lt);
                if (ltZ > maxZ) maxZ = ltZ;
                if (p90Lt > 0) { sumP90 += p90Lt; scbItemN++; }
                if (GetBool(scb, "scbMultiEchelonSafetyStock", true)) totalSafety += gwSs;
                totalCvar += GetNum(scbM, "cvarCostUsd", 0);

                string dCode = "", dLabel = "", sev = "ok", expl = "", custNote = "Ships complete inside Master Kit (" + kittingDc + ").";
                int kitCommitHorizon = Math.Max(0, effectiveLead - stdKitLead);

                if (cat == "ZLAB")
                {
                    dCode = "SERVICE_LABOR"; dLabel = "RP Install Service Line"; sev = "info";
                    expl = "Non-physical labor line; gated by Opportunity flags.installation = true (CPQ-11).";
                }
                else if (isBa && exclBa)
                {
                    dCode = "BLOCKED_BA"; dLabel = "BLOCKED: BA Discontinued / Stop-Replen (#544/#555)"; sev = "err"; baCount++;
                    expl = "Stop-Replenishment=1 / Plant Status BA: blocked from kitting & EWM adjustments; swap to active SKU (CPQ-34).";
                    custNote = "Substitution Required -> notify RSR/Customer before release."; alertCount++;
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ExceptionCase" }, { "targetQueue", "RPAQueue" }, { "sku", sku }, { "detail", expl } });
                }
                else if (cat == "ZTAS" && stripZtas)
                {
                    dCode = "AUTO_STRIP_ZTAS"; dLabel = "Auto-Stripped Factory Direct (ZTAS) -> Day-0 PO"; sev = "info"; ztasCount++;
                    expl = "5-digit Special Order auto-stripped from kit so vendor PO fires immediately without waiting for kit wave.";
                    custNote = "Factory-Direct drop ship ETA " + chosenLt + "d tracked independently.";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "PeelEvent" }, { "targetQueue", "FactoryDirectPO" }, { "sku", sku }, { "detail", expl } });
                }
                else if (isHazmat && exclHazmat)
                {
                    dCode = "EXCLUDED_HAZMAT"; dLabel = "Excluded from Kit Carton (Hazmat DOT/EWM)"; sev = "warn"; exclCount++;
                    expl = "Hazmat=Y: excluded from enclosed kit box; ships via compliant hazardous ground/MRO parcel.";
                    custNote = "Separate compliant hazmat parcel (" + (holdToRdd ? "held to match RDD" : "immediate dispatch") + ").";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "PeelEvent" }, { "targetQueue", "HazmatCompliance" }, { "sku", sku }, { "detail", expl } });
                }
                else if (isDoor && exclDoor)
                {
                    dCode = "EXCLUDED_OVERSIZED"; dLabel = "Excluded: Oversized / Fragile Door Guard"; sev = "warn"; exclCount++;
                    expl = "Prevent strap-on kit damage: oversized door/fragile item routed on protected flat rack / local delivery.";
                    custNote = "Delivered separately on protected racks (" + (holdToRdd ? "RDD-aligned" : "independent ETA") + ").";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "PeelEvent" }, { "targetQueue", "FlatRackDelivery" }, { "sku", sku }, { "detail", expl } });
                }
                else if (isAppl && applPallet)
                {
                    dCode = "APPLIANCE_PALLET"; dLabel = "Dedicated Appliance Pallet + 2-Day Linehaul SLA"; sev = "info"; applCount++;
                    expl = "Appliance/HVAC rule: dedicated cone/sticker pallet (P4) with CG-06 arrival gate prior to route build.";
                    custNote = "Ships on dedicated protected appliance pallet aligned to kit RDD.";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ShipmentEvent" }, { "targetQueue", "DedicatedPallet" }, { "sku", sku }, { "detail", expl } });
                }
                else if (cat == "ZTNF" && reqFabShop && !kitFabShop)
                {
                    dCode = "FAB_SHOP_REROUTE"; dLabel = "Peeled: No EWM Fab Shop @ " + kittingDc + " -> Hub Fab"; sev = "warn"; linehaulCount++;
                    expl = "Enosix VC Custom Blind (ZTNF) cannot fabricate at " + kittingDc + "; routed to nearest Fab Shop + linehaul buffer.";
                    custNote = "Custom fabrication routed via Hub Fab Shop; +" + kitTransitDays + "d linehaul buffer."; alertCount++;
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ConsolidationEvent" }, { "targetQueue", "FabShopLinehaul" }, { "sku", sku }, { "detail", expl } });
                }
                else if (fulfillmentMode.IndexOf("WHOLESALE", StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    dCode = "WHOLESALE_FLEX"; dLabel = "Wholesale/MRO Multi-DC FlexLogic (" + localDc + ")"; sev = "ok"; directFlexCount++;
                    expl = "Standard MRO FlexLogic evaluates Local DC -> Backup DC 1 -> Backup DC 2 without kitting bundle wait.";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "CrossShipEvent" }, { "targetQueue", "MROFlex" }, { "sku", sku }, { "detail", expl } });
                }
                else if (orderLeadDays > var1Horizon)
                {
                    dCode = "BATCH_DEFERRED"; dLabel = "Held in Kit -> Auto-Check @ RDD-" + var2Recheck + "d (Var2)"; sev = "info"; batchDefCount++;
                    expl = "Order lead (" + orderLeadDays + "d) > Var1 (" + var1Horizon + "d): kept intact in kit so Blue Yonder front-loaded POs arrive before RDD-" + var2Recheck + "d batch check (Golden Rule: do not alter future kits).";
                }
                else if (!kitElig && !expandAssort)
                {
                    dCode = "PEEL_NON_ELIGIBLE"; dLabel = "Peeled: Non-Kit-Eligible -> MRO Flex" + (holdToRdd ? " (RDD Hold)" : ""); sev = "warn"; directFlexCount++;
                    expl = "SKU lacks Z-RP Kit Eligible flag and Assortment Expansion is OFF; peeled from kit to direct MRO flex.";
                    custNote = "Ships separately (" + (holdToRdd ? "RDD Hold prevents early arrival" : "immediate dispatch") + ")."; alertCount++;
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "PeelEvent" }, { "targetQueue", "MROFlex" }, { "sku", sku }, { "detail", expl } });
                }
                else if (effectiveAtp >= qty)
                {
                    if (!kitElig && dcStocked && expandAssort)
                    {
                        dCode = "EXPANDED_IN_KIT"; dLabel = "Keep in Kit (Assortment Expanded: DC Floor Stocked)"; sev = "ok"; expandedCount++;
                        expl = "Previously peeled SKU automatically included in kit because " + kittingDc + " holds " + trueFloor + " floor units >= " + qty + ".";
                    }
                    else
                    {
                        dCode = "KEEP_IN_KIT"; dLabel = "Keep in Master Kit @ " + kittingDc + " (Floor ATP=" + trueFloor + ")"; sev = "ok"; inKitCount++;
                        expl = "Physical Floor QOH (" + floorQoh + ") - Committed (" + commQty + ") - Storage916 (" + s916Qty + ") = " + trueFloor + " >= " + qty + ". Green for wave!";
                    }
                }
                else if (protectFutureKits && projectedAvail >= qty && replDays <= kitCommitHorizon)
                {
                    dCode = "WAIT_FOR_SUPPLY_PRESERVE_KIT"; dLabel = "Preserve Future Kit: Wait for Replenishment (ETA " + replDays + "d <= Commit " + kitCommitHorizon + "d)"; sev = "ok"; waitPreserveCount++;
                    expl = "Slide Step 8 Golden Rule: Current Floor ATP (" + trueFloor + ") is short of " + qty + ", but Incoming Replenishment (+" + expRepl + "u in " + replDays + "d) meets Kit Commit Date (" + kitCommitHorizon + "d). Do NOT modify future kit!";
                    custNote = "Kit preserved intact on replenishment schedule (Projected=" + projectedAvail + "u).";
                    deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ConsolidationEvent" }, { "targetQueue", "WaitForSupplyPreserveKit" }, { "sku", sku }, { "detail", expl } });
                }
                else
                {
                    if (peelMode == "CONSOLIDATE_LINEHAUL_FIRST" && spokeAvail >= qty && kitTransitDays <= maxLinehaulSla)
                    {
                        if (kitLaborUtil > maxLaborCap)
                        {
                            dCode = "LABOR_GUARD_MRO_FLEX"; dLabel = "Labor Guard (" + kittingDc + " " + kitLaborUtil + "% > " + maxLaborCap + "%) -> Flex from " + spokeDc + (holdToRdd ? " + RDD Hold" : ""); sev = "warn"; laborGuardCount++;
                            expl = "Floor short at " + kittingDc + " (TrueFloor=" + trueFloor + ", PaperCO09=" + paperAtp + "). " + spokeDc + " has " + spokeAvail + "u, but " + kittingDc + " labor (" + kitLaborUtil + "%) > cap (" + maxLaborCap + "%) -> direct MRO flex with RDD Hold.";
                            custNote = "Separate direct shipment from " + spokeDc + " held for Customer RDD to avoid early delivery."; alertCount++;
                            deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "CrossShipEvent" }, { "targetQueue", "NotificationEvent" }, { "sku", sku }, { "detail", expl } });
                        }
                        else
                        {
                            dCode = "LINEHAUL_MATCHUP"; dLabel = "Linehaul Match-Up (" + spokeDc + " -> " + kittingDc + ") + Kit Label #475"; sev = "ok"; linehaulCount++;
                            expl = kittingDc + " True Floor=" + trueFloor + " (<" + qty + "; Paper CO09=" + paperAtp + " had " + pastDuePo + "u past-due PO). " + spokeDc + " linehauls " + qty + "u via Mvt 313->315 with CG-06 Arrival Gate.";
                            custNote = "Consolidated via overnight linehaul into Master Kit (1 delivery box to property!).";
                            deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ConsolidationEvent" }, { "targetQueue", "LinehaulMatchUp475" }, { "sku", sku }, { "detail", expl } });
                        }
                    }
                    else if (spokeAvail >= qty)
                    {
                        dCode = "PEEL_MRO_FLEX"; dLabel = "Peeled to Direct MRO Flex (" + spokeDc + ")" + (holdToRdd ? " + RDD Hold" : ""); sev = "warn"; directFlexCount++;
                        expl = kittingDc + " short (TrueFloor=" + trueFloor + "); peeled to standard MRO Flex from " + spokeDc + " (" + spokeAvail + "u avail)" + (holdToRdd ? " with RDD Hold Guard." : " (ships immediately).");
                        custNote = "Split Shipment Alert sent to Order Contact + RSR (" + spokeDc + " -> Site)."; alertCount++;
                        deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "PeelEvent" }, { "targetQueue", "NotificationEvent" }, { "sku", sku }, { "detail", expl } });
                    }
                    else
                    {
                        dCode = "PEEL_BACKORDER"; dLabel = "Peeled to Local Backorder + Proactive ETA Alert"; sev = "err"; directFlexCount++; alertCount++;
                        expl = "All regional DCs short of " + qty + "u; peeled from kit so remaining lines ship complete on time; PO expedited.";
                        custNote = "Proactive Backorder Notification & Recovery ETA emailed to Customer & RSR.";
                        deepMapEvents.Add(new Dictionary<string, object> { { "eventType", "ExceptionCase" }, { "targetQueue", "RPAQueue" }, { "sku", sku }, { "detail", expl } });
                    }
                }

                lineDecisions.Add(new Dictionary<string, object>
                {
                    { "lineId", GetStr(ln, "lineId") },
                    { "sku", sku },
                    { "description", desc },
                    { "sapItemCategory", cat },
                    { "qty", qty },
                    { "floorQoh", floorQoh },
                    { "committedQty", commQty },
                    { "storage916Qty", s916Qty },
                    { "unreceivedPastDuePoQty", pastDuePo },
                    { "expectedReplenishmentQty", expRepl },
                    { "incomingReplenishmentDays", replDays },
                    { "zstockNegativeQty", zstockNeg },
                    { "projectedQty", projectedAvail },
                    { "atpResult", paperAtp >= qty ? "PASS" : "SHORT" },
                    { "co09Result", trueFloor >= qty ? "FLOOR_OK" : "PO_DEPENDENCY" },
                    { "zstockResult", zstockNeg < 0 ? "NEGATIVE (" + zstockNeg + ")" : "CLEAN" },
                    { "paperAtp", paperAtp },
                    { "trueFloorAvail", trueFloor },
                    { "spokeDc", spokeDc },
                    { "spokeFloorAvail", spokeAvail },
                    { "decisionCode", dCode },
                    { "decisionLabel", dLabel },
                    { "severity", sev },
                    { "explanation", expl },
                    { "holdToRdd", holdToRdd },
                    { "customerNotification", custNote },
                    { "eoqOptimalQty", eoqOpt },
                    { "gravesWillemsSafetyStock", gwSs },
                    { "leadDaysQuantile", chosenLt }
                });
            }

            string parentKitSku = GetStr(q, "parentKitSku", "KIT-RENO-1BR");
            int parentKitQty = (int)GetNum(q, "parentKitQty", 10);
            string unitNumber = GetStr(q, "unitNumber", "UNIT-TBD");
            bool fpConv = GetBool(q, "floorplanConverted", true);
            bool edsVal = GetBool(q, "edsValidated", true);
            bool outVal = GetBool(q, "outboundPrintValidated", true);

            var workflowSteps9 = new ArrayList
            {
                new Dictionary<string, object> { { "step", 1 }, { "title", "Start at Quote" }, { "status", "COMPLETED" }, { "detail", "Quote=" + qid } },
                new Dictionary<string, object> { { "step", 2 }, { "title", "Convert Using Floor Plan" }, { "status", fpConv ? "COMPLETED" : "PENDING" }, { "detail", fpConv ? "Floorplan child parts mapped" : "Pending floorplan pick" } },
                new Dictionary<string, object> { { "step", 3 }, { "title", "Set Parent Quantity" }, { "status", "COMPLETED" }, { "detail", parentKitSku + " x " + parentKitQty } },
                new Dictionary<string, object> { { "step", 4 }, { "title", "Build Order & Availability" }, { "status", "COMPLETED" }, { "detail", "ATP+CO09+ZSTOCK | " + checkTimingMode } },
                new Dictionary<string, object> { { "step", 5 }, { "title", "Handle Backordered Kits" }, { "status", (baCount + directFlexCount) > 0 ? "RESOLVED_FLEX" : "CLEAN" }, { "detail", "WaitPreserve=" + waitPreserveCount + ", Linehaul=" + linehaulCount + ", Flex=" + directFlexCount } },
                new Dictionary<string, object> { { "step", 6 }, { "title", "Confirm Delivery Setup" }, { "status", edsVal ? "COMPLETED" : "REVIEW" }, { "detail", "EDS & Installation verified" } },
                new Dictionary<string, object> { { "step", 7 }, { "title", "Save/Reopen & Unit #" }, { "status", string.IsNullOrEmpty(unitNumber) || unitNumber.StartsWith("PENDING") ? "PENDING" : "COMPLETED" }, { "detail", "unitNumber=" + unitNumber } },
                new Dictionary<string, object> { { "step", 8 }, { "title", "Daily ZSTOCK Review" }, { "status", dailyZstockRev ? "ACTIVE_GUARD" : "OFF" }, { "detail", protectFutureKits ? "Golden Rule Active: Preserves future kits" : "Today-only short check" } },
                new Dictionary<string, object> { { "step", 9 }, { "title", "Outbound Print Validation" }, { "status", outboundPrintVal && outVal ? "VALIDATED" : "EXCEPTION_QUEUE" }, { "detail", "DeepMap Events=" + deepMapEvents.Count } }
            };

            string phasingMode = GetStr(scb, "forecastTimePhasingMode", "FRONT_LOAD_FIRST_MONDAY");
            double qMo = Math.Max(40.0, totalDemand);
            var legacyWeekly = new ArrayList { Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1) };
            var activeWeekly = (phasingMode == "FRONT_LOAD_FIRST_MONDAY")
                ? new ArrayList { Math.Round(qMo, 1), 0.0, 0.0, 0.0 }
                : new ArrayList { Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1), Math.Round(qMo * 0.25, 1) };

            double bwrBefore = 1.62;
            double bwrAfter = (phasingMode == "FRONT_LOAD_FIRST_MONDAY" ? 1.08 : 1.48) - (trueFloorMode ? 0.06 : 0.0);

            var result = new Dictionary<string, object>
            {
                { "evaluatedAt", UtcNowIso() },
                { "activePreset", GetStr(hc, "activePreset") },
                { "quoteId", qid },
                { "customer", GetStr(q, "customer") },
                { "parentKitSku", parentKitSku },
                { "parentKitQty", parentKitQty },
                { "unitNumber", unitNumber },
                { "orgType", orgType },
                { "salesArea", GetStr(org, "salesAreaRouting", "SALES_AREA_20_UNIFIED") },
                { "fulfillmentMode", fulfillmentMode },
                { "localDc", localDc },
                { "kittingDc", kittingDc },
                { "kittingDcName", kittingDcName },
                { "kittingDcLaborUtilPct", kitLaborUtil },
                { "kittingDcFabShop", kitFabShop },
                { "timingDecision", new Dictionary<string, object> {
                    { "orderToRddDays", orderLeadDays },
                    { "creditHoldDays", creditHoldDays },
                    { "adjustedRddShiftDays", rddShift },
                    { "effectiveKittingLeadDays", effectiveLead },
                    { "immediateCheckHorizonDays", var1Horizon },
                    { "scheduledRecheckLeadDays", var2Recheck },
                    { "checkTimingMode", checkTimingMode },
                    { "deliveryBlock", delivBlock },
                    { "inventoryCommitmentStatus", commitStatus }
                }},
                { "forecastComparison", new Dictionary<string, object> {
                    { "monthlyDemandUnits", Math.Round(qMo, 1) },
                    { "phasingMode", phasingMode },
                    { "legacyWeekly", legacyWeekly },
                    { "activeWeekly", activeWeekly },
                    { "mulesoft30dReservationQty", Math.Round(qMo, 1) },
                    { "bullwhipBefore", bwrBefore },
                    { "bullwhipAfter", Math.Round(bwrAfter, 2) }
                }},
                { "scbSummary", new Dictionary<string, object> {
                    { "serviceLevelPct", GetNum(scb, "scbEoqServiceLevelPct", 95.0) },
                    { "survivalQuantile", GetStr(scb, "scbLeadTimeSurvivalQuantile", "p90") },
                    { "avgP90LeadDays", scbItemN > 0 ? Math.Round(sumP90 / scbItemN, 1) : 8.0 },
                    { "totalMultiEchelonSafetyStock", Math.Round(totalSafety, 0) },
                    { "totalCvarUsd", Math.Round(totalCvar, 0) },
                    { "maxEoqZScore", Math.Round(maxZ, 2) },
                    { "quipuEmaAlpha", GetNum(scb, "scbQuipuEmaAlpha", 0.90) }
                }},
                { "summaryCounts", new Dictionary<string, object> {
                    { "totalLines", lineDecisions.Count },
                    { "inKitCount", inKitCount },
                    { "expandedToKitCount", expandedCount },
                    { "waitPreserveCount", waitPreserveCount },
                    { "linehaulMatchupCount", linehaulCount },
                    { "laborGuardFlexCount", laborGuardCount },
                    { "directFlexCount", directFlexCount },
                    { "autoStripZtasCount", ztasCount },
                    { "excludedHazardDoorCount", exclCount },
                    { "appliancePalletCount", applCount },
                    { "blockedBaCount", baCount },
                    { "batchDeferredCount", batchDefCount },
                    { "paperAtpFalseGreenRiskCount", paperRiskCount },
                    { "proactiveAlertsCount", alertCount }
                }},
                { "workflowSteps9", workflowSteps9 },
                { "deepMapEvents", deepMapEvents },
                { "lineDecisions", lineDecisions }
            };
            _relational["lastHeuristicsEvaluation"] = result;
            return result;
        }

        private static ArrayList EnsureList(Dictionary<string, object> dict, string key)
        {
            object v;
            if (dict.TryGetValue(key, out v) && v is ArrayList) return (ArrayList)v;
            if (v is object[]) { var al = new ArrayList((object[])v); dict[key] = al; return al; }
            var created = new ArrayList();
            dict[key] = created;
            return created;
        }

        private static Dictionary<string, object> EnsureDict(Dictionary<string, object> dict, string key)
        {
            object v;
            if (dict.TryGetValue(key, out v) && v is Dictionary<string, object>) return (Dictionary<string, object>)v;
            var created = new Dictionary<string, object>();
            dict[key] = created;
            return created;
        }

        private static string GetStr(Dictionary<string, object> d, string key, string fallback = "")
        {
            if (d == null) return fallback;
            object v;
            return d.TryGetValue(key, out v) && v != null ? Convert.ToString(v) : fallback;
        }

        private static double GetNum(Dictionary<string, object> d, string key, double fallback = 0.0)
        {
            if (d == null) return fallback;
            object v;
            if (d.TryGetValue(key, out v) && v != null)
            {
                double parsed;
                if (double.TryParse(Convert.ToString(v), out parsed)) return parsed;
            }
            return fallback;
        }

        private static bool GetBool(Dictionary<string, object> d, string key, bool fallback = false)
        {
            if (d == null) return fallback;
            object v;
            if (d.TryGetValue(key, out v) && v != null)
            {
                bool parsed;
                if (bool.TryParse(Convert.ToString(v), out parsed)) return parsed;
            }
            return fallback;
        }

        private void PruneTemp()
        {
            long now = NowEpoch();
            var sessions = EnsureList(_temp, "activeSessions");
            var aliveSessions = new ArrayList();
            foreach (object obj in sessions)
            {
                var s = obj as Dictionary<string, object>;
                if (s == null) continue;
                long last = (long)GetNum(s, "lastSeenEpoch", now);
                if (now - last <= SessionTtlSeconds) aliveSessions.Add(s);
            }
            _temp["activeSessions"] = aliveSessions;

            var locks = EnsureList(_temp, "entityLocks");
            var activeLocks = new ArrayList();
            foreach (object obj in locks)
            {
                var lk = obj as Dictionary<string, object>;
                if (lk == null) continue;
                long exp = (long)GetNum(lk, "expiresEpoch", now + 60);
                if (exp >= now) activeLocks.Add(lk);
            }
            _temp["entityLocks"] = activeLocks;
        }

        private Dictionary<string, object> BuildStateEnvelope()
        {
            lock (_stateLock)
            {
                PruneTemp();
                int rev = (int)GetNum(_relational, "revision", 1);
                int trev = (int)GetNum(_temp, "revision", 1);
                return new Dictionary<string, object>
                {
                    { "ok", true },
                    { "revision", rev },
                    { "tempRevision", trev },
                    { "serverTime", UtcNowIso() },
                    { "relational", _relational },
                    { "temp", _temp }
                };
            }
        }

        private void AppendAudit(string actor, string persona, string action, string obj, string details)
        {
            var events = EnsureList(_relational, "events");
            events.Add(new Dictionary<string, object>
            {
                { "id", "EVT-" + NowEpoch() + "-" + Guid.NewGuid().ToString("N").Substring(0, 4) },
                { "time", UtcNowIso() },
                { "actor", actor },
                { "persona", persona },
                { "action", action },
                { "object", obj },
                { "details", details }
            });
            while (events.Count > 1500) events.RemoveAt(0);
        }

        private void BroadcastSse(string eventType)
        {
            string dataJson;
            lock (_stateLock)
            {
                var packet = new Dictionary<string, object>
                {
                    { "type", eventType },
                    { "state", BuildStateEnvelope() }
                };
                dataJson = NewSerializer().Serialize(packet);
            }
            byte[] payload = Encoding.UTF8.GetBytes("event: sync\ndata: " + dataJson + "\n\n");
            PushRawToSseClients(payload);
        }

        private void PushRawToSseClients(byte[] bytes)
        {
            lock (_sseLock)
            {
                for (int i = _sseClients.Count - 1; i >= 0; i--)
                {
                    var c = _sseClients[i];
                    if (!c.Alive) { _sseClients.RemoveAt(i); continue; }
                    try
                    {
                        lock (c.WriteLock)
                        {
                            c.Stream.Write(bytes, 0, bytes.Length);
                            c.Stream.Flush();
                        }
                    }
                    catch
                    {
                        c.Alive = false;
                        try { c.Client.Close(); } catch {}
                        _sseClients.RemoveAt(i);
                    }
                }
            }
        }

        private Dictionary<string, object> FindByKey(ArrayList list, string keyField, string value)
        {
            foreach (object obj in list)
            {
                var d = obj as Dictionary<string, object>;
                if (d != null && string.Equals(GetStr(d, keyField), value, StringComparison.OrdinalIgnoreCase))
                    return d;
            }
            return null;
        }

        private static object CloneJsonValue(object v)
        {
            var dict = v as Dictionary<string, object>;
            if (dict != null)
            {
                var copy = new Dictionary<string, object>();
                foreach (var kv in dict) copy[kv.Key] = CloneJsonValue(kv.Value);
                return copy;
            }
            var list = v as ArrayList;
            if (list != null)
            {
                var arr = new ArrayList();
                foreach (object item in list) arr.Add(CloneJsonValue(item));
                return arr;
            }
            var objArr = v as object[];
            if (objArr != null)
            {
                var arr = new ArrayList();
                foreach (object item in objArr) arr.Add(CloneJsonValue(item));
                return arr;
            }
            return v;
        }

        private static bool TryParseUtcIso(string text, out DateTime dtUtc)
        {
            dtUtc = DateTime.MinValue;
            if (string.IsNullOrEmpty(text)) return false;
            return DateTime.TryParse(
                text,
                System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal,
                out dtUtc
            );
        }

        private static int StageDefaultProbability(string stage)
        {
            switch (stage)
            {
                case "Lead": return 10;
                case "Qualified": return 25;
                case "Property Walk": return 45;
                case "Ready for Quote": return 65;
                case "Quoted": return 75;
                case "Quote Presented": return 85;
                case "Quote Won": return 95;
                case "Project In Progress": return 100;
                case "Closed Lost": return 0;
                default: return 25;
            }
        }

        private void RecomputeQuotePricing(Dictionary<string, object> q, Dictionary<string, object> opp, ArrayList items)
        {
            var lines = EnsureList(q, "lines");
            double quoteDisc = GetNum(q, "quoteDiscountPct", 0.0);
            double bmsDisc = GetNum(q, "bmsDiscountPct", 0.0);
            double ewallet = GetNum(q, "ewalletApplied", 0.0);
            double grossTotal = 0.0;
            double netBeforeWallet = 0.0;
            double costTotal = 0.0;

            foreach (object obj in lines)
            {
                var ln = obj as Dictionary<string, object>;
                if (ln == null) continue;
                string sku = GetStr(ln, "sku").Trim().ToUpperInvariant();
                var it = string.IsNullOrEmpty(sku) ? null : FindByKey(items, "sku", sku);
                double qty = Math.Max(0.0, GetNum(ln, "qty", 0.0));
                double unit = GetNum(ln, "unit", 0.0);
                if (unit <= 0.0 && it != null) { unit = GetNum(it, "price", 0.0); ln["unit"] = unit; }
                double lineDisc = Math.Max(0.0, Math.Min(90.0, GetNum(ln, "lineDiscountPct", 0.0)));
                double fpDisc = Math.Max(0.0, Math.Min(90.0, GetNum(ln, "floorplanDiscountPct", 0.0)));
                double mult = Math.Max(0.0, (1.0 - lineDisc / 100.0) * (1.0 - fpDisc / 100.0) * (1.0 - quoteDisc / 100.0) * (1.0 - bmsDisc / 100.0));
                double gross = qty * unit;
                double net = gross * mult;
                double unitCost = it != null ? GetNum(it, "cost", unit * 0.62) : unit * 0.62;
                ln["lineNetTotal"] = Math.Round(net, 2);
                grossTotal += gross;
                netBeforeWallet += net;
                costTotal += qty * unitCost;
            }

            double netAfterWallet = Math.Max(0.0, netBeforeWallet - ewallet);
            double marginPct = netAfterWallet > 0.0 ? Math.Round(((netAfterWallet - costTotal) / netAfterWallet) * 100.0, 2) : 0.0;
            double floorPct = GetNum(q, "marginFloorPct", 24.0);
            q["approvedMarginPct"] = marginPct;
            q["grossSubtotal"] = Math.Round(grossTotal, 2);
            q["netSubtotal"] = Math.Round(netAfterWallet, 2);
            q["totalCost"] = Math.Round(costTotal, 2);

            bool autoEligible = marginPct >= floorPct;
            double denom = Math.Max(0.05, 1.0 - (floorPct / 100.0));
            double targetNetNeeded = costTotal / denom;
            double liftNeeded = autoEligible ? 0.0 : Math.Round(Math.Max(0.0, targetNetNeeded - netAfterWallet), 2);
            double maxDiscPct = grossTotal > 0.0 ? Math.Round(Math.Max(0.0, (1.0 - ((targetNetNeeded + ewallet) / grossTotal)) * 100.0), 2) : 0.0;

            q["pricingGuidance"] = new Dictionary<string, object>
            {
                { "autoApproveEligible", autoEligible },
                { "currentMarginPct", marginPct },
                { "marginFloorPct", floorPct },
                { "revenueLiftNeeded", liftNeeded },
                { "recommendedMaxQuoteDiscountPct", maxDiscPct },
                { "rule", autoEligible ? "CPQ-45 Auto-Approve Eligible" : "CPQ-46/47 Escalation or Remediation Required" }
            };

            if (opp != null)
            {
                var acct = FindByKey(EnsureList(_relational, "accounts"), "accountId", GetStr(opp, "accountId"));
                if (acct != null && string.IsNullOrEmpty(GetStr(q, "priceProtectionUntil")))
                {
                    string pp = GetStr(acct, "priceProtectionUntil");
                    if (!string.IsNullOrEmpty(pp)) q["priceProtectionUntil"] = pp;
                }
            }
        }

        private void RunOsqPipelineInternal(string actor, string persona, Dictionary<string, object> opts)
        {
            var opps = EnsureList(_relational, "opportunities");
            var quotes = EnsureList(_relational, "quotes");
            var items = EnsureList(_relational, "items");
            var fb = EnsureDict(_relational, "forecastBatch");
            var eb = EnsureDict(fb, "emergencyBrake");

            bool autoClearExpired = (opts != null && GetBool(opts, "autoClearExpired", false));
            DateTime nowUtc = DateTime.UtcNow;

            if (autoClearExpired)
            {
                foreach (object oObj in opps)
                {
                    var o = oObj as Dictionary<string, object>;
                    if (o == null) continue;
                    string cond = GetStr(o, "opportunityCondition");
                    if (!string.IsNullOrEmpty(cond))
                    {
                        DateTime clearAt;
                        if (TryParseUtcIso(GetStr(o, "conditionAutoClearsAt"), out clearAt) && clearAt <= nowUtc)
                        {
                            o["opportunityCondition"] = null;
                            o["conditionAutoClearsAt"] = null;
                            AppendAudit(actor, persona, "opportunity.condition_autocleared", GetStr(o, "opportunityId"), "CPQ-9 auto-cleared after 180d");
                        }
                    }
                }
            }

            var oppMap = new Dictionary<string, Dictionary<string, object>>(StringComparer.OrdinalIgnoreCase);
            int excludedProFormaCount = 0;
            foreach (object oObj in opps)
            {
                var o = oObj as Dictionary<string, object>;
                if (o == null) continue;
                string oid = GetStr(o, "opportunityId");
                if (!string.IsNullOrEmpty(oid)) oppMap[oid] = o;
                string cond = GetStr(o, "opportunityCondition");
                if (cond.Equals("Pro Forma", StringComparison.OrdinalIgnoreCase) || cond.Equals("MOG", StringComparison.OrdinalIgnoreCase))
                {
                    excludedProFormaCount++;
                }
            }

            double proration = (opts != null && opts.ContainsKey("prorationFactor"))
                ? GetNum(opts, "prorationFactor", GetNum(fb, "prorationFactor", 0.75))
                : GetNum(fb, "prorationFactor", 0.75);
            proration = Math.Max(0.1, Math.Min(1.0, proration));
            string profile = GetStr(_relational, "governanceProfile", GetStr(fb, "governanceProfile", "adaptive"));

            var skuDemand = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
            var pmHandoff = new ArrayList();
            int eligibleCount = 0;
            int skusSubstituted = 0;
            int suppressedUnits = 0;
            bool hasCutover = false;

            foreach (object qObj in quotes)
            {
                var q = qObj as Dictionary<string, object>;
                if (q == null) continue;
                string st = GetStr(q, "status");
                bool isPrim = GetBool(q, "isPrimary", false);
                if (!st.Equals("Accepted", StringComparison.OrdinalIgnoreCase) || !isPrim) continue;

                string oid = GetStr(q, "opportunityId");
                Dictionary<string, object> opp = (!string.IsNullOrEmpty(oid) && oppMap.ContainsKey(oid)) ? oppMap[oid] : null;
                if (opp != null)
                {
                    string cond = GetStr(opp, "opportunityCondition");
                    if (cond.Equals("Pro Forma", StringComparison.OrdinalIgnoreCase) || cond.Equals("MOG", StringComparison.OrdinalIgnoreCase))
                        continue;
                }

                eligibleCount++;
                int quotedSum = 0;
                int orderedSum = 0;

                foreach (object lObj in EnsureList(q, "lines"))
                {
                    var ln = lObj as Dictionary<string, object>;
                    if (ln == null) continue;
                    int qQty = (int)Math.Max(0, Math.Round(GetNum(ln, "qty", 0.0)));
                    int oQty = (int)Math.Max(0, Math.Round(GetNum(ln, "orderedQty", 0.0)));
                    int rem = Math.Max(0, qQty - oQty);
                    quotedSum += qQty;
                    orderedSum += oQty;
                    if (rem <= 0) continue;

                    string sku = GetStr(ln, "sku").Trim().ToUpperInvariant();
                    if (string.IsNullOrEmpty(sku)) continue;
                    var it = FindByKey(items, "sku", sku);
                    if (it != null && GetStr(it, "itemType").Equals("Labor", StringComparison.OrdinalIgnoreCase)) continue;
                    if (it != null && GetStr(it, "status").Equals("Discontinued", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(GetStr(it, "replacement")))
                    {
                        hasCutover = true;
                        string rep = GetStr(it, "replacement").Trim().ToUpperInvariant();
                        skuDemand[sku] = (skuDemand.ContainsKey(sku) ? skuDemand[sku] : 0.0) + (rem * 0.5);
                        skuDemand[rep] = (skuDemand.ContainsKey(rep) ? skuDemand[rep] : 0.0) + (rem * 0.5);
                        skusSubstituted++;
                        continue;
                    }
                    skuDemand[sku] = (skuDemand.ContainsKey(sku) ? skuDemand[sku] : 0.0) + rem;
                }

                int holdDays = 30;
                if (opp != null)
                {
                    var fl = EnsureDict(opp, "flags");
                    holdDays = GetBool(fl, "coordinatedDelivery", false) ? 45 : (int)GetNum(opp, "forecastHoldDays", 30);
                }

                pmHandoff.Add(new Dictionary<string, object>
                {
                    { "quoteId", GetStr(q, "id") },
                    { "opportunityId", oid },
                    { "sapQuoteNumber", GetStr(q, "sapQuoteNumber", "SAP-QT-PENDING") },
                    { "lastSapOrderNumber", GetStr(q, "lastSapOrderNumber", "") },
                    { "quotedUnits", quotedSum },
                    { "orderedUnits", orderedSum },
                    { "remainingUnits", Math.Max(0, quotedSum - orderedSum) },
                    { "forecastHoldDays", holdDays },
                    { "handoffTarget", "Project Lifecycle Management API (CPQ-58)" }
                });
            }

            if (skuDemand.ContainsKey("SKU-ELEC-2001") && !skuDemand.ContainsKey("SKU-ELEC-1001"))
            {
                hasCutover = true;
            }

            var buckets = new ArrayList();
            var reservations = new ArrayList();
            double byTotalUnits = 0.0;
            string dayTag = nowUtc.ToString("yyyyMMdd", System.Globalization.CultureInfo.InvariantCulture);

            var hcPipeline = EnsureHeuristicsConfig();
            var scbPipeline = EnsureDict(hcPipeline, "forecastAndScb");
            bool frontLoadMonday = string.Equals(GetStr(scbPipeline, "forecastTimePhasingMode", "FRONT_LOAD_FIRST_MONDAY"), "FRONT_LOAD_FIRST_MONDAY", StringComparison.OrdinalIgnoreCase);

            foreach (var kv in skuDemand)
            {
                string sku = kv.Key;
                double openUnits = kv.Value;
                var it = FindByKey(items, "sku", sku);
                string desc = it != null ? GetStr(it, "description", sku) : sku;
                string origin = it != null ? GetStr(it, "origin", "DOMESTIC") : "DOMESTIC";

                double w1, w2, w3, w4, w5, w6;
                if (frontLoadMonday)
                {
                    w1 = Math.Round(openUnits * 0.55 * proration, 1);
                    w2 = Math.Round(openUnits * 0.15, 1);
                    w3 = Math.Round(openUnits * 0.10, 1);
                    w4 = Math.Round(openUnits * 0.10, 1);
                    w5 = Math.Round(openUnits * 0.05, 1);
                    w6 = Math.Round(Math.Max(0.0, openUnits - (openUnits * 0.55 + w2 + w3 + w4 + w5)), 1);
                }
                else
                {
                    w1 = Math.Round(openUnits * 0.20 * proration, 1);
                    w2 = Math.Round(openUnits * 0.20, 1);
                    w3 = Math.Round(openUnits * 0.20, 1);
                    w4 = Math.Round(openUnits * 0.20, 1);
                    w5 = Math.Round(openUnits * 0.10, 1);
                    w6 = Math.Round(Math.Max(0.0, openUnits - (openUnits * 0.20 + w2 + w3 + w4 + w5)), 1);
                }
                double rowTotal = Math.Round(w1 + w2 + w3 + w4 + w5 + w6, 1);
                byTotalUnits += rowTotal;

                buckets.Add(new Dictionary<string, object>
                {
                    { "sku", sku },
                    { "description", desc },
                    { "origin", origin },
                    { "w1", w1 },
                    { "w2", w2 },
                    { "w3", w3 },
                    { "w4", w4 },
                    { "w5", w5 },
                    { "w6", w6 },
                    { "total", rowTotal }
                });

                reservations.Add(new Dictionary<string, object>
                {
                    { "reservationId", "RES-SAP-" + dayTag + "-" + sku },
                    { "sku", sku },
                    { "qty", Math.Round(Math.Min(openUnits, rowTotal * 0.6), 1) },
                    { "plant", "1010" },
                    { "sloc", "0001" },
                    { "movementType", "261" },
                    { "status", (sku == "SKU-ELEC-1001" && hasCutover) ? "REPLACED_AT_W03" : "READY" }
                });
            }

            if (opts != null && GetBool(opts, "resetBrake", false))
            {
                eb["status"] = "HELD";
                eb["tripped"] = true;
            }
            string ebStatus = GetStr(eb, "status", "HELD");
            fb["taskState"] = (ebStatus == "OVERRIDDEN") ? "ACCEPTED" : (GetBool(eb, "tripped", false) ? "HELD" : "ACCEPTED");
            fb["batchId"] = "BATCH-" + dayTag + "-" + (int)GetNum(_relational, "revision", 1);
            fb["governanceProfile"] = profile;
            fb["prorationFactor"] = proration;
            fb["eligibleQuotesCount"] = eligibleCount;
            fb["excludedProFormaCount"] = excludedProFormaCount;
            fb["skusSubstituted"] = skusSubstituted;
            fb["suppressedUnits"] = suppressedUnits;
            fb["byPublishedUnits"] = Math.Round(byTotalUnits, 2);
            fb["weeklyBuckets"] = buckets;
            fb["sapReservations"] = reservations;
            fb["pmHandoff"] = pmHandoff;
            fb["lastRunAt"] = UtcNowIso();

            EvaluateHeuristicsOrder(opts);
            AppendAudit(actor, persona, "osq.pipeline.completed", GetStr(fb, "batchId"),
                string.Format(System.Globalization.CultureInfo.InvariantCulture, "Eligible={0}, ExcludedProForma={1}, PublishedUnits={2}, PMHandoffs={3}",
                    eligibleCount, excludedProFormaCount, fb["byPublishedUnits"], pmHandoff.Count));
        }

        private Dictionary<string, object> MutateRelational(Dictionary<string, object> body, out int httpStatus)
        {
            httpStatus = 200;
            string action = GetStr(body, "action").Trim();
            string actor = GetStr(body, "actor", "User");
            string persona = GetStr(body, "persona", "RSR / Seller");
            var payload = body.ContainsKey("payload") && body["payload"] is Dictionary<string, object>
                ? (Dictionary<string, object>)body["payload"]
                : new Dictionary<string, object>();

            lock (_stateLock)
            {
                var accounts = EnsureList(_relational, "accounts");
                var opps = EnsureList(_relational, "opportunities");
                var budgets = EnsureList(_relational, "budgets");
                var items = EnsureList(_relational, "items");
                var quotes = EnsureList(_relational, "quotes");
                var floorplans = EnsureList(_relational, "floorplans");

                if (action == "sync.full")
                {
                    string[] syncKeys = { "accounts", "opportunities", "budgets", "items", "quotes", "floorplans", "forecastBatch", "marketplaceShards", "connectors", "changes", "snapshots", "heuristicsConfig", "lastHeuristicsEvaluation", "deepMapFlexLogicDomain" };
                    foreach (string k in syncKeys)
                    {
                        if (payload.ContainsKey(k) && payload[k] != null) _relational[k] = payload[k];
                    }
                    AppendAudit(actor, persona, "relational.full_sync", "osq_relational_store", "Synchronized state from live client");
                }
                else if (action == "opportunity.create")
                {
                    string acctId = GetStr(payload, "accountId");
                    var acct = FindByKey(accounts, "accountId", acctId);
                    if (acct == null) { httpStatus = 400; return ErrorObj("Unknown accountId: " + acctId); }
                    if (GetStr(acct, "status").Equals("Closed", StringComparison.OrdinalIgnoreCase))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-1 Blocked: Account '" + GetStr(acct, "name") + "' has Closed status.");
                    }
                    var flags = EnsureDict(payload, "flags");
                    bool coord = GetBool(flags, "coordinatedDelivery", false);
                    if (coord) flags["kitted"] = true;
                    int holdDays = coord ? 45 : (int)GetNum(payload, "forecastHoldDays", 30);
                    string oppId = GetStr(payload, "opportunityId", "OPP-RP-" + NowEpoch());
                    var opp = new Dictionary<string, object>
                    {
                        { "opportunityId", oppId },
                        { "parentOpportunityId", payload.ContainsKey("parentOpportunityId") ? payload["parentOpportunityId"] : null },
                        { "isTopLink", GetBool(payload, "isTopLink", false) },
                        { "accountId", acctId },
                        { "name", GetStr(payload, "name", "New RP Opportunity") },
                        { "ownerRole", persona },
                        { "stage", GetStr(payload, "stage", "Qualified") },
                        { "segment", GetStr(payload, "segment", "All") },
                        { "estimatedAmount", GetNum(payload, "estimatedAmount", 0.0) },
                        { "propertyWalkRequired", GetBool(payload, "propertyWalkRequired", true) },
                        { "tempoEnabled", GetBool(payload, "tempoEnabled", false) && GetStr(payload, "segment") == "National Accounts" },
                        { "forecastHoldDays", holdDays },
                        { "flags", flags }
                    };
                    opps.Add(opp);
                    AppendAudit(actor, persona, "opportunity.created", oppId, GetStr(opp, "name"));
                }
                else if (action == "item.upsert_batch")
                {
                    var rows = payload.ContainsKey("items") && payload["items"] is ArrayList ? (ArrayList)payload["items"] : new ArrayList();
                    foreach (object obj in rows)
                    {
                        var r = obj as Dictionary<string, object>;
                        if (r == null) continue;
                        string sku = GetStr(r, "sku").Trim().ToUpperInvariant();
                        r["sku"] = sku;
                        r["updated"] = UtcNowIso();
                        var ex = FindByKey(items, "sku", sku);
                        if (ex != null)
                        {
                            foreach (var kv in r) ex[kv.Key] = kv.Value;
                        }
                        else
                        {
                            items.Add(r);
                        }
                    }
                    AppendAudit(actor, persona, "item.upsert_batch", rows.Count + " SKUs", GetStr(payload, "source", "API"));
                }
                else if (action == "item.swap_discontinued")
                {
                    string oldSku = GetStr(payload, "oldSku").Trim().ToUpperInvariant();
                    string newSku = GetStr(payload, "newSku").Trim().ToUpperInvariant();
                    var newItem = FindByKey(items, "sku", newSku);
                    if (newItem == null || GetStr(newItem, "status") != "Active")
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-34: Replacement SKU '" + newSku + "' is not an Active item.");
                    }
                    double newPrice = GetNum(newItem, "price", 0.0);
                    var touchedQuotes = new List<string>();
                    foreach (object qObj in quotes)
                    {
                        var q = qObj as Dictionary<string, object>;
                        if (q == null) continue;
                        string st = GetStr(q, "status");
                        if (st == "Accepted" || st == "Expired" || st == "Cancelled") continue;
                        bool touched = false;
                        foreach (object lObj in EnsureList(q, "lines"))
                        {
                            var ln = lObj as Dictionary<string, object>;
                            if (ln != null && string.Equals(GetStr(ln, "sku"), oldSku, StringComparison.OrdinalIgnoreCase))
                            {
                                ln["sku"] = newSku;
                                if (newPrice > 0) ln["unit"] = newPrice;
                                touched = true;
                            }
                        }
                        if (touched) touchedQuotes.Add(GetStr(q, "id"));
                    }
                    AppendAudit(actor, persona, "item.bulk_swap", oldSku, "Swapped " + oldSku + " -> " + newSku + " on: " + string.Join(", ", touchedQuotes.ToArray()));
                }
                else if (action == "quote.validate_vc_line")
                {
                    var attrs = EnsureDict(payload, "vcAttributes");
                    if (!string.IsNullOrEmpty(GetStr(attrs, "blindSize")) && string.IsNullOrEmpty(GetStr(attrs, "blindMounting")))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-25 VC Constraint Blocked: Blind Mounting cannot be blank when Blind Size is used.");
                    }
                    var q = FindByKey(quotes, "id", GetStr(payload, "quoteId"));
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found"); }
                    if (payload.ContainsKey("line") && payload["line"] != null) EnsureList(q, "lines").Add(payload["line"]);
                    AppendAudit(actor, persona, "quote.vc_line_added", GetStr(q, "id"), "Validated SAP VC line");
                }
                else if (action == "quote.request_change")
                {
                    string qid = GetStr(payload, "quoteId");
                    string note = GetStr(payload, "note");
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found"); }
                    q["status"] = "Revision requested";
                    AppendAudit(actor, persona, "customer.change_requested", qid, note);
                }
                else if (action == "quote.accept")
                {
                    string qid = GetStr(payload, "quoteId");
                    string signer = GetStr(payload, "signer", actor);
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found"); }
                    foreach (object lObj in EnsureList(q, "lines"))
                    {
                        var ln = lObj as Dictionary<string, object>;
                        if (ln == null) continue;
                        string sku = GetStr(ln, "sku");
                        var it = FindByKey(items, "sku", sku);
                        if (it == null || GetStr(it, "status") != "Active")
                        {
                            httpStatus = 400;
                            return ErrorObj("CPQ-34 / CPQ-61 Blocked: SKU '" + sku + "' is Discontinued or unknown. Swap to active replacement first.");
                        }
                    }
                    q["status"] = "Accepted";
                    q["signedRofAttached"] = true;
                    q["acceptedBy"] = signer;
                    q["acceptedAt"] = UtcNowIso();
                    string linkedOppId = GetStr(q, "opportunityId");
                    if (!string.IsNullOrEmpty(linkedOppId))
                    {
                        var linkedOpp = FindByKey(opps, "opportunityId", linkedOppId);
                        if (linkedOpp != null && GetStr(linkedOpp, "stage") != "Project In Progress")
                        {
                            linkedOpp["stage"] = "Quote Won";
                            linkedOpp["probability"] = 95;
                        }
                    }
                    AppendAudit(actor, persona, "customer.accepted", qid, "Accepted by " + signer);
                    RunOsqPipelineInternal(actor, persona, null);
                }
                else if (action == "forecast.emergency_brake")
                {
                    string decision = GetStr(payload, "decision", "HELD").ToUpperInvariant();
                    var fb = EnsureDict(_relational, "forecastBatch");
                    var eb = EnsureDict(fb, "emergencyBrake");
                    eb["status"] = decision;
                    eb["tripped"] = (decision != "OVERRIDDEN");
                    eb["resolvedBy"] = actor;
                    eb["resolvedAt"] = UtcNowIso();
                    fb["taskState"] = (decision == "OVERRIDDEN") ? "ACCEPTED" : "QUARANTINED";
                    AppendAudit(actor, persona, "forecast.emergency_brake." + decision.ToLowerInvariant(), GetStr(fb, "batchId", "BATCH"), "Decision by " + actor);
                }
                else if (action == "marketplace.tokenize")
                {
                    string assetId = GetStr(payload, "asset_id", "osq-shard-" + NowEpoch());
                    var shards = EnsureList(_relational, "marketplaceShards");
                    var shard = new Dictionary<string, object>
                    {
                        { "asset_id", assetId },
                        { "token_id", GetStr(payload, "token_id", "tok-hub-osq-" + NowEpoch()) },
                        { "axis", GetStr(payload, "axis", "entirety") },
                        { "title", GetStr(payload, "title", "x_OSQ Curated Forecast Governance Shard") },
                        { "category", "supply_chain_" + GetStr(payload, "domain", "forecasting") },
                        { "marketplace_scope", GetStr(payload, "marketplace_scope", "hub") },
                        { "org_id", GetStr(payload, "org_id", "org-blackbulls-hideout-01") },
                        { "hub_id", GetStr(payload, "hub_id", "hub-floor-main") },
                        { "supply_chain_domain", GetStr(payload, "domain", "forecasting") },
                        { "sku_ref", GetStr(payload, "sku_ref", "SKU-HVAC-3001") },
                        { "batch_id", GetStr(payload, "batch_id", "BATCH-20261121-001") },
                        { "forecast_horizon", GetStr(payload, "forecast_horizon", "26-weeks") },
                        { "sla_target", GetStr(payload, "sla_target", "QUIPU Curated + SAP 261 Synced") },
                        { "shard_count", (int)GetNum(payload, "shard_count", 500) },
                        { "available_shards", (int)GetNum(payload, "shard_count", 500) },
                        { "current_shard_price", GetNum(payload, "shard_price", 12.5) },
                        { "royalty_rate", 0.02 },
                        { "quality_score", 0.98 },
                        { "protocol", "gard-shard/v2" },
                        { "domain", "SiCi_SQRT(-1)" },
                        { "envelope_digest", Sha256Hex(NewSerializer().Serialize(payload)) }
                    };
                    shards.Insert(0, shard);
                    AppendAudit(actor, persona, "marketplace.shard.tokenized", assetId, "Scope=" + GetStr(shard, "marketplace_scope"));
                }
                else if (action == "change.upsert")
                {
                    var changes = EnsureList(_relational, "changes");
                    string cid = GetStr(payload, "id");
                    var ex = FindByKey(changes, "id", cid);
                    if (ex != null) { foreach (var kv in payload) ex[kv.Key] = kv.Value; }
                    else changes.Add(payload);
                    AppendAudit(actor, persona, "change." + GetStr(payload, "status", "updated").ToLowerInvariant(), cid, GetStr(payload, "object"));
                }
                else if (action == "snapshot.create")
                {
                    EnsureList(_relational, "snapshots").Add(payload);
                    AppendAudit(actor, persona, "snapshot.created", GetStr(payload, "id", "SNAP"), GetStr(payload, "note"));
                }
                else if (action == "connector.upsert")
                {
                    var connectors = EnsureList(_relational, "connectors");
                    string cid = GetStr(payload, "id");
                    var ex = FindByKey(connectors, "id", cid);
                    if (ex != null) { foreach (var kv in payload) ex[kv.Key] = kv.Value; }
                    else connectors.Add(payload);
                    AppendAudit(actor, persona, "connector.saved", cid, GetStr(payload, "name"));
                }
                else if (action == "crm.account.upsert")
                {
                    string aid = GetStr(payload, "accountId", "ACC-" + NowEpoch());
                    var ex = FindByKey(accounts, "accountId", aid);
                    if (ex == null)
                    {
                        ex = new Dictionary<string, object>
                        {
                            { "accountId", aid },
                            { "status", "Active" },
                            { "creditStatus", "Clear" },
                            { "segment", "All" },
                            { "ewalletBalance", 0.0 }
                        };
                        accounts.Add(ex);
                    }
                    foreach (var kv in payload)
                    {
                        if (kv.Key != "accountId") ex[kv.Key] = kv.Value;
                    }
                    ex["accountId"] = aid;
                    AppendAudit(actor, persona, "crm.account.saved", aid, GetStr(ex, "name"));
                }
                else if (action == "crm.opportunity.advance_stage")
                {
                    string oid = GetStr(payload, "opportunityId");
                    var opp = FindByKey(opps, "opportunityId", oid);
                    if (opp == null) { httpStatus = 404; return ErrorObj("Opportunity not found: " + oid); }

                    string acctId = GetStr(opp, "accountId");
                    var acct = FindByKey(accounts, "accountId", acctId);
                    if (acct != null && GetStr(acct, "status").Equals("Closed", StringComparison.OrdinalIgnoreCase))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-1 Blocked: Cannot modify opportunity on Closed account '" + GetStr(acct, "name") + "'.");
                    }

                    if (GetBool(payload, "autoClear180", false))
                    {
                        DateTime clearAt;
                        if (TryParseUtcIso(GetStr(opp, "conditionAutoClearsAt"), out clearAt) && clearAt <= DateTime.UtcNow)
                        {
                            opp["opportunityCondition"] = null;
                            opp["conditionAutoClearsAt"] = null;
                            AppendAudit(actor, persona, "opportunity.condition_autocleared", oid, "CPQ-9 cleared >180d placeholder");
                        }
                    }

                    if (payload.ContainsKey("opportunityCondition"))
                    {
                        object condObj = payload["opportunityCondition"];
                        opp["opportunityCondition"] = condObj;
                        string condStr = condObj == null ? "" : Convert.ToString(condObj);
                        if (condStr == "Pro Forma" || condStr == "MOG")
                        {
                            opp["conditionAutoClearsAt"] = GetStr(payload, "conditionAutoClearsAt", DateTime.UtcNow.AddDays(180).ToString("yyyy-MM-ddTHH:mm:ssZ", System.Globalization.CultureInfo.InvariantCulture));
                        }
                        else
                        {
                            opp["conditionAutoClearsAt"] = null;
                        }
                    }

                    string[] oppCopyFields = { "name", "segment", "estimatedAmount", "targetBudget", "serviceSolution", "expectedCloseDate", "qualificationQuestionsYes", "propertyWalkRequired", "walkSummary", "projectLocationOverride", "stageAgeDays" };
                    foreach (string f in oppCopyFields)
                    {
                        if (payload.ContainsKey(f)) opp[f] = payload[f];
                    }
                    if (payload.ContainsKey("flags") && payload["flags"] is Dictionary<string, object>)
                    {
                        var fl = EnsureDict(opp, "flags");
                        foreach (var kv in (Dictionary<string, object>)payload["flags"]) fl[kv.Key] = kv.Value;
                    }
                    var oppFlags = EnsureDict(opp, "flags");
                    if (GetBool(oppFlags, "coordinatedDelivery", false))
                    {
                        oppFlags["kitted"] = true;
                        opp["forecastHoldDays"] = 45;
                    }
                    else
                    {
                        opp["forecastHoldDays"] = (int)GetNum(opp, "forecastHoldDays", 30);
                    }

                    string targetStage = GetStr(payload, "targetStage", GetStr(payload, "stage", GetStr(opp, "stage", "Qualified")));
                    if (!targetStage.Equals("Lead", StringComparison.OrdinalIgnoreCase) && !targetStage.Equals("Closed Lost", StringComparison.OrdinalIgnoreCase))
                    {
                        int qYes = (int)GetNum(opp, "qualificationQuestionsYes", 0);
                        double estAmt = GetNum(opp, "estimatedAmount", 0.0);
                        if (qYes < 1)
                        {
                            httpStatus = 400;
                            return ErrorObj("CPQ-5 Blocked: At least 1 qualification question must be answered Yes before advancing past Lead.");
                        }
                        if (estAmt <= 0.0)
                        {
                            httpStatus = 400;
                            return ErrorObj("CPQ-14 Blocked: Estimated Amount must exceed $0 before entering Qualified or later stages.");
                        }
                    }
                    if (targetStage.Equals("Property Walk", StringComparison.OrdinalIgnoreCase) && !GetBool(opp, "propertyWalkRequired", true))
                    {
                        targetStage = "Ready for Quote";
                    }

                    string prevStage = GetStr(opp, "stage");
                    opp["stage"] = targetStage;
                    opp["probability"] = payload.ContainsKey("probability") ? (int)GetNum(payload, "probability", StageDefaultProbability(targetStage)) : StageDefaultProbability(targetStage);
                    if (!string.Equals(prevStage, targetStage, StringComparison.OrdinalIgnoreCase) && !payload.ContainsKey("stageAgeDays"))
                    {
                        opp["stageAgeDays"] = 0;
                    }
                    AppendAudit(actor, persona, "crm.opportunity.stage_advanced", oid, prevStage + " -> " + targetStage);
                }
                else if (action == "budget.upsert")
                {
                    string bid = GetStr(payload, "budgetId", "BDG-" + NowEpoch());
                    var ex = FindByKey(budgets, "budgetId", bid);
                    string cloneFrom = GetStr(payload, "cloneFromBudgetId");
                    if (ex == null)
                    {
                        if (!string.IsNullOrEmpty(cloneFrom))
                        {
                            var src = FindByKey(budgets, "budgetId", cloneFrom);
                            if (src == null) { httpStatus = 404; return ErrorObj("Clone source budget not found: " + cloneFrom); }
                            ex = (Dictionary<string, object>)CloneJsonValue(src);
                            ex["budgetId"] = bid;
                            ex["isMogTemplate"] = false;
                            ex["linkedQuoteId"] = null;
                            ex["status"] = "Draft CAPEX";
                        }
                        else
                        {
                            ex = new Dictionary<string, object>
                            {
                                { "budgetId", bid },
                                { "opportunityId", GetStr(payload, "opportunityId") },
                                { "accountId", GetStr(payload, "accountId") },
                                { "title", GetStr(payload, "title", "New Holon CAPEX Budget Scenario") },
                                { "budgetMode", GetStr(payload, "budgetMode", "Live CAPEX") },
                                { "quoteType", GetStr(payload, "quoteType", "PI / Turns") },
                                { "occupancyMultiplier", 1.0 },
                                { "targetCapexBudget", 50000.0 },
                                { "contingencyPct", 5.0 },
                                { "taxPct", 7.25 },
                                { "freightEstimate", 0.0 },
                                { "bmsDiscountPct", 0.0 },
                                { "ewalletApplied", 0.0 },
                                { "isProForma", false },
                                { "isMogTemplate", false },
                                { "status", "Draft CAPEX" },
                                { "floorplanGroups", new ArrayList() },
                                { "lines", new ArrayList() }
                            };
                        }
                        budgets.Add(ex);
                    }
                    foreach (var kv in payload)
                    {
                        if (kv.Key != "budgetId" && kv.Key != "cloneFromBudgetId")
                        {
                            ex[kv.Key] = CloneJsonValue(kv.Value);
                        }
                    }
                    ex["budgetId"] = bid;
                    ex["updatedAt"] = UtcNowIso();
                    AppendAudit(actor, persona, "budget.saved", bid, GetStr(ex, "title"));
                }
                else if (action == "budget.promote_to_quote")
                {
                    string bid = GetStr(payload, "budgetId");
                    var bdg = FindByKey(budgets, "budgetId", bid);
                    if (bdg == null) { httpStatus = 404; return ErrorObj("Budget scenario not found: " + bid); }

                    string oid = GetStr(payload, "opportunityId", GetStr(bdg, "opportunityId"));
                    var opp = string.IsNullOrEmpty(oid) ? null : FindByKey(opps, "opportunityId", oid);
                    string acctId = GetStr(payload, "accountId", opp != null ? GetStr(opp, "accountId") : GetStr(bdg, "accountId"));
                    var acct = string.IsNullOrEmpty(acctId) ? null : FindByKey(accounts, "accountId", acctId);
                    if (acct != null && GetStr(acct, "status").Equals("Closed", StringComparison.OrdinalIgnoreCase))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-1 Blocked: Cannot promote budget for Closed account '" + GetStr(acct, "name") + "'.");
                    }

                    bool isProForma = GetBool(bdg, "isProForma", false) || GetBool(bdg, "isMogTemplate", false) ||
                        (opp != null && GetStr(opp, "opportunityCondition").Equals("Pro Forma", StringComparison.OrdinalIgnoreCase));
                    bool convertToLive = GetBool(payload, "convertProFormaToLive", false);
                    if (isProForma && !convertToLive)
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-8 Blocked: Pro Forma / MOG budgets cannot promote to a live Primary Quote unless convertProFormaToLive=true.");
                    }
                    if (convertToLive)
                    {
                        bdg["isProForma"] = false;
                        bdg["isMogTemplate"] = false;
                        bdg["budgetMode"] = "Live CAPEX";
                        if (opp != null)
                        {
                            opp["opportunityCondition"] = null;
                            opp["conditionAutoClearsAt"] = null;
                        }
                    }

                    double occMult = Math.Max(0.1, GetNum(bdg, "occupancyMultiplier", 1.0));
                    string qid = GetStr(payload, "quoteId", GetStr(bdg, "linkedQuoteId", "CPQ-" + NowEpoch()));
                    var existingQ = FindByKey(quotes, "id", qid);
                    bool isNewQuote = (existingQ == null);
                    var q = existingQ ?? new Dictionary<string, object>();
                    q["id"] = qid;
                    q["opportunityId"] = oid;
                    q["accountId"] = acctId;
                    q["budgetId"] = bid;
                    q["customer"] = acct != null ? GetStr(acct, "name", "Customer") : GetStr(payload, "customer", "HD Supply Customer");
                    q["source"] = "CPQ";
                    q["quoteType"] = GetStr(bdg, "quoteType", "PI / Turns");
                    q["hospitalityQuoteType"] = bdg.ContainsKey("hospitalityQuoteType") ? bdg["hospitalityQuoteType"] : null;
                    q["version"] = existingQ != null ? (int)GetNum(existingQ, "version", 1) + 1 : 1;
                    q["status"] = "Draft";
                    q["approvalStatus"] = "Draft";
                    q["approvalMode"] = "Pending";
                    q["isPrimary"] = true;
                    q["taxPct"] = GetNum(bdg, "taxPct", 7.25);
                    q["marginFloorPct"] = GetNum(q, "marginFloorPct", 24.0);
                    q["quoteDiscountPct"] = GetNum(q, "quoteDiscountPct", 0.0);
                    q["bmsDiscountPct"] = GetNum(bdg, "bmsDiscountPct", 0.0);
                    q["ewalletApplied"] = GetNum(bdg, "ewalletApplied", 0.0);
                    q["rofDetailLevel"] = GetStr(q, "rofDetailLevel", "floorplan");
                    if (acct != null && !string.IsNullOrEmpty(GetStr(acct, "priceProtectionUntil")))
                    {
                        q["priceProtectionUntil"] = GetStr(acct, "priceProtectionUntil");
                    }

                    var qLines = new ArrayList();
                    int idx = 1;
                    foreach (object blObj in EnsureList(bdg, "lines"))
                    {
                        var bl = blObj as Dictionary<string, object>;
                        if (bl == null) continue;
                        string sku = GetStr(bl, "sku").Trim().ToUpperInvariant();
                        int scaledQty = (int)Math.Max(1, Math.Round(GetNum(bl, "qty", 1.0) * occMult));
                        double unit = GetNum(bl, "unit", 0.0);
                        string grp = GetStr(bl, "group", "General");
                        string fpId = "FP-" + qid + "-" + idx;
                        var lnDict = new Dictionary<string, object>
                        {
                            { "lineId", "LN-" + idx },
                            { "sku", sku },
                            { "qty", scaledQty },
                            { "orderedQty", 0 },
                            { "unit", unit },
                            { "group", grp },
                            { "floorplanId", fpId },
                            { "floorplanDiscountPct", 0.0 },
                            { "lineDiscountPct", 0.0 }
                        };
                        if (bl.ContainsKey("vcAttributes") && bl["vcAttributes"] != null)
                        {
                            lnDict["vcAttributes"] = CloneJsonValue(bl["vcAttributes"]);
                        }
                        qLines.Add(lnDict);
                        idx++;
                    }
                    q["lines"] = qLines;
                    if (isNewQuote) quotes.Add(q);

                    // CPQ-70: enforce single primary quote per opportunity
                    if (!string.IsNullOrEmpty(oid))
                    {
                        foreach (object sqObj in quotes)
                        {
                            var sq = sqObj as Dictionary<string, object>;
                            if (sq != null && string.Equals(GetStr(sq, "opportunityId"), oid, StringComparison.OrdinalIgnoreCase))
                            {
                                sq["isPrimary"] = string.Equals(GetStr(sq, "id"), qid, StringComparison.OrdinalIgnoreCase);
                            }
                        }
                    }

                    // Sync floorplans
                    var groups = EnsureList(bdg, "floorplanGroups");
                    int fpSeq = 1;
                    foreach (object gObj in groups)
                    {
                        var g = gObj as Dictionary<string, object>;
                        if (g == null) continue;
                        string gName = GetStr(g, "name", "Floorplan " + fpSeq);
                        string fpId = "FP-" + qid + "-" + fpSeq;
                        var exFp = FindByKey(floorplans, "floorplanId", fpId);
                        if (exFp == null)
                        {
                            floorplans.Add(new Dictionary<string, object>
                            {
                                { "floorplanId", fpId },
                                { "quoteId", qid },
                                { "name", gName },
                                { "floorplanNumber", string.Format(System.Globalization.CultureInfo.InvariantCulture, "FP-{0:000}", fpSeq) },
                                { "units", (int)GetNum(g, "units", 1) },
                                { "beds", (int)GetNum(g, "beds", 1) },
                                { "baths", (int)GetNum(g, "baths", 1) }
                            });
                        }
                        fpSeq++;
                    }

                    RecomputeQuotePricing(q, opp, items);
                    bdg["status"] = "Promoted to Primary Quote";
                    bdg["linkedQuoteId"] = qid;
                    bdg["updatedAt"] = UtcNowIso();

                    if (opp != null)
                    {
                        string st = GetStr(opp, "stage");
                        if (st == "Lead" || st == "Qualified" || st == "Property Walk" || st == "Ready for Quote")
                        {
                            opp["stage"] = "Quoted";
                            opp["probability"] = 75;
                        }
                        double netSub = GetNum(q, "netSubtotal", 0.0);
                        if (netSub > 0.0) opp["estimatedAmount"] = netSub;
                    }
                    _relational["selectedQuoteId"] = qid;
                    AppendAudit(actor, persona, "budget.promoted_to_quote", bid, "Promoted to Primary Quote " + qid + " (CPQ-70)");
                }
                else if (action == "cpq.quote.upsert")
                {
                    string qid = GetStr(payload, "id", GetStr(payload, "quoteId", "CPQ-" + NowEpoch()));
                    var existing = FindByKey(quotes, "id", qid);
                    var q = existing ?? new Dictionary<string, object>
                    {
                        { "id", qid },
                        { "version", 1 },
                        { "status", "Draft" },
                        { "approvalStatus", "Draft" },
                        { "approvalMode", "Pending" },
                        { "isPrimary", false },
                        { "taxPct", 7.25 },
                        { "marginFloorPct", 24.0 },
                        { "quoteDiscountPct", 0.0 },
                        { "bmsDiscountPct", 0.0 },
                        { "ewalletApplied", 0.0 },
                        { "rofDetailLevel", "floorplan" },
                        { "lines", new ArrayList() }
                    };

                    string oid = GetStr(payload, "opportunityId", GetStr(q, "opportunityId"));
                    var opp = string.IsNullOrEmpty(oid) ? null : FindByKey(opps, "opportunityId", oid);
                    string acctId = GetStr(payload, "accountId", opp != null ? GetStr(opp, "accountId") : GetStr(q, "accountId"));
                    var acct = string.IsNullOrEmpty(acctId) ? null : FindByKey(accounts, "accountId", acctId);
                    if (acct != null && GetStr(acct, "status").Equals("Closed", StringComparison.OrdinalIgnoreCase))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-1 Blocked: Cannot create/update quote for Closed account '" + GetStr(acct, "name") + "'.");
                    }

                    // Validate candidate lines before mutating stored quote
                    ArrayList candidateLines = payload.ContainsKey("lines") ? EnsureList(payload, "lines") : EnsureList(q, "lines");
                    foreach (object lObj in candidateLines)
                    {
                        var ln = lObj as Dictionary<string, object>;
                        if (ln == null) continue;
                        string sku = GetStr(ln, "sku").Trim().ToUpperInvariant();
                        var it = string.IsNullOrEmpty(sku) ? null : FindByKey(items, "sku", sku);
                        bool isLabor = (it != null && GetStr(it, "itemType").Equals("Labor", StringComparison.OrdinalIgnoreCase)) || sku.StartsWith("LAB-");
                        if (isLabor)
                        {
                            bool installEnabled = (opp != null && GetBool(EnsureDict(opp, "flags"), "installation", false));
                            if (!installEnabled)
                            {
                                httpStatus = 400;
                                return ErrorObj("CPQ-11 Blocked: Labor SKU '" + sku + "' requires Opportunity flags.installation = true.");
                            }
                        }
                        if (it != null && GetBool(it, "vcRequired", false))
                        {
                            var attrs = EnsureDict(ln, "vcAttributes");
                            if (string.IsNullOrEmpty(GetStr(attrs, "blindSize")) || string.IsNullOrEmpty(GetStr(attrs, "blindMounting")))
                            {
                                httpStatus = 400;
                                return ErrorObj("CPQ-25 VC Constraint Blocked: SKU '" + sku + "' requires both blindSize and blindMounting.");
                            }
                        }
                    }

                    foreach (var kv in payload)
                    {
                        if (kv.Key != "quoteId" && kv.Key != "autoSubmitApproval")
                        {
                            q[kv.Key] = CloneJsonValue(kv.Value);
                        }
                    }
                    q["id"] = qid;
                    if (!string.IsNullOrEmpty(oid)) q["opportunityId"] = oid;
                    if (!string.IsNullOrEmpty(acctId)) q["accountId"] = acctId;
                    if (existing == null) quotes.Add(q);

                    if (GetBool(q, "isPrimary", false) && !string.IsNullOrEmpty(oid))
                    {
                        foreach (object sqObj in quotes)
                        {
                            var sq = sqObj as Dictionary<string, object>;
                            if (sq != null && string.Equals(GetStr(sq, "opportunityId"), oid, StringComparison.OrdinalIgnoreCase))
                            {
                                sq["isPrimary"] = string.Equals(GetStr(sq, "id"), qid, StringComparison.OrdinalIgnoreCase);
                            }
                        }
                    }

                    RecomputeQuotePricing(q, opp, items);
                    if (GetBool(payload, "autoSubmitApproval", false))
                    {
                        var guide = EnsureDict(q, "pricingGuidance");
                        if (GetBool(guide, "autoApproveEligible", false))
                        {
                            q["approvalStatus"] = "Approved-Pricing";
                            q["approvalMode"] = "Auto-Approved (CPQ-45)";
                            q["status"] = "Quoted";
                        }
                    }
                    AppendAudit(actor, persona, "cpq.quote.saved", qid, string.Format(System.Globalization.CultureInfo.InvariantCulture, "PM={0}%, Lines={1}", GetNum(q, "approvedMarginPct", 0.0), EnsureList(q, "lines").Count));
                }
                else if (action == "cpq.quote.approval")
                {
                    string qid = GetStr(payload, "quoteId", GetStr(payload, "id"));
                    string decision = GetStr(payload, "decision", "submit").Trim().ToLowerInvariant();
                    string justif = GetStr(payload, "justification").Trim();
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found: " + qid); }
                    var opp = FindByKey(opps, "opportunityId", GetStr(q, "opportunityId"));
                    RecomputeQuotePricing(q, opp, items);

                    double marginPct = GetNum(q, "approvedMarginPct", 0.0);
                    double floorPct = GetNum(q, "marginFloorPct", 24.0);
                    bool forceEsc = GetBool(payload, "forceEscalation", false);

                    if (decision == "submit")
                    {
                        if (marginPct >= floorPct && !forceEsc)
                        {
                            q["approvalStatus"] = "Approved-Pricing";
                            q["approvalMode"] = "Auto-Approved (CPQ-45)";
                            q["approvalJustification"] = string.IsNullOrEmpty(justif) ? "Meets margin floor threshold." : justif;
                            q["status"] = "Quoted";
                        }
                        else
                        {
                            if (string.IsNullOrEmpty(justif))
                            {
                                httpStatus = 400;
                                return ErrorObj("CPQ-42 Blocked: Below-floor / escalated margin submission requires non-empty justification.");
                            }
                            q["approvalStatus"] = "Pending-Approval";
                            q["approvalMode"] = "Pricing Team Queue (CPQ-46)";
                            q["approvalJustification"] = justif;
                            q["status"] = "Pending Pricing Approval";
                        }
                    }
                    else if (decision == "recall")
                    {
                        q["approvalStatus"] = "Draft";
                        q["approvalMode"] = "Recalled by Seller (CPQ-44)";
                        q["status"] = "Draft";
                    }
                    else if (decision == "approve")
                    {
                        q["approvalStatus"] = "Approved-Pricing";
                        q["approvalMode"] = "Pricing Team Approved (" + actor + ")";
                        if (!string.IsNullOrEmpty(justif)) q["approvalJustification"] = justif;
                        q["approvedBy"] = actor;
                        q["approvedAt"] = UtcNowIso();
                        q["status"] = "Quoted";
                    }
                    else if (decision == "reject")
                    {
                        q["approvalStatus"] = "Rejected-Pricing";
                        q["approvalMode"] = "Pricing Rejected (" + actor + ")";
                        if (!string.IsNullOrEmpty(justif)) q["approvalJustification"] = justif;
                        q["status"] = "Revision requested";
                    }
                    else
                    {
                        httpStatus = 400;
                        return ErrorObj("Unknown approval decision: " + decision);
                    }
                    AppendAudit(actor, persona, "cpq.quote.approval." + decision, qid, "Status=" + GetStr(q, "approvalStatus"));
                }
                else if (action == "cpq.quote.price_refresh")
                {
                    string qid = GetStr(payload, "quoteId", GetStr(payload, "id"));
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found: " + qid); }
                    var opp = FindByKey(opps, "opportunityId", GetStr(q, "opportunityId"));

                    string ppDateStr = GetStr(q, "priceProtectionUntil");
                    DateTime ppDate;
                    bool overridePp = GetBool(payload, "overridePriceProtection", false);
                    if (!overridePp && TryParseUtcIso(ppDateStr, out ppDate) && ppDate > DateTime.UtcNow)
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-63 Blocked: Price Protection active until " + ppDateStr + " (pass overridePriceProtection=true to force market refresh).");
                    }

                    int updatedLines = 0;
                    foreach (object lObj in EnsureList(q, "lines"))
                    {
                        var ln = lObj as Dictionary<string, object>;
                        if (ln == null) continue;
                        double qQty = GetNum(ln, "qty", 0.0);
                        double oQty = GetNum(ln, "orderedQty", 0.0);
                        if (qQty - oQty <= 0.0) continue; // only refresh remaining unordered lines
                        var it = FindByKey(items, "sku", GetStr(ln, "sku"));
                        if (it != null)
                        {
                            double catalogPrice = GetNum(it, "price", 0.0);
                            if (catalogPrice > 0.0)
                            {
                                ln["unit"] = catalogPrice;
                                updatedLines++;
                            }
                        }
                    }
                    q["version"] = (int)GetNum(q, "version", 1) + 1;
                    q["lastPriceRefreshAt"] = UtcNowIso();
                    RecomputeQuotePricing(q, opp, items);
                    AppendAudit(actor, persona, "cpq.quote.price_refreshed", qid, "v" + q["version"] + ", refreshedLines=" + updatedLines);
                }
                else if (action == "cpq.order.place")
                {
                    string qid = GetStr(payload, "quoteId", GetStr(payload, "id"));
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found: " + qid); }
                    if (!GetStr(q, "status").Equals("Accepted", StringComparison.OrdinalIgnoreCase))
                    {
                        httpStatus = 400;
                        return ErrorObj("CPQ-55 Blocked: Quote '" + qid + "' must be Accepted before placing a staged SAP Order.");
                    }

                    var reqLines = EnsureList(payload, "lines");
                    var qLines = EnsureList(q, "lines");
                    int unitsPlaced = 0;

                    if (reqLines.Count == 0)
                    {
                        // Default: order all remaining units
                        foreach (object lObj in qLines)
                        {
                            var ln = lObj as Dictionary<string, object>;
                            if (ln == null) continue;
                            int rem = (int)Math.Max(0, GetNum(ln, "qty", 0.0) - GetNum(ln, "orderedQty", 0.0));
                            if (rem > 0)
                            {
                                ln["orderedQty"] = (int)GetNum(ln, "qty", 0.0);
                                unitsPlaced += rem;
                            }
                        }
                    }
                    else
                    {
                        foreach (object rObj in reqLines)
                        {
                            var rl = rObj as Dictionary<string, object>;
                            if (rl == null) continue;
                            string lid = GetStr(rl, "lineId");
                            string sku = GetStr(rl, "sku");
                            int orderQty = (int)GetNum(rl, "orderQty", GetNum(rl, "qty", 0.0));
                            if (orderQty <= 0) continue;

                            Dictionary<string, object> targetLn = !string.IsNullOrEmpty(lid) ? FindByKey(qLines, "lineId", lid) : null;
                            if (targetLn == null && !string.IsNullOrEmpty(sku)) targetLn = FindByKey(qLines, "sku", sku);
                            if (targetLn == null) { httpStatus = 404; return ErrorObj("Quote line not found for order: " + (string.IsNullOrEmpty(lid) ? sku : lid)); }

                            int quoted = (int)GetNum(targetLn, "qty", 0.0);
                            int ordered = (int)GetNum(targetLn, "orderedQty", 0.0);
                            int rem = Math.Max(0, quoted - ordered);
                            if (orderQty > rem)
                            {
                                httpStatus = 400;
                                return ErrorObj("CPQ-56 Blocked: Cannot order " + orderQty + " on '" + GetStr(targetLn, "sku") + "' (remaining=" + rem + ").");
                            }
                            targetLn["orderedQty"] = ordered + orderQty;
                            unitsPlaced += orderQty;
                        }
                    }

                    string sapOrderNo = GetStr(payload, "sapOrderNumber", "SAP-ORD-" + DateTime.UtcNow.ToString("yyyyMMdd", System.Globalization.CultureInfo.InvariantCulture) + "-" + (NowEpoch() % 10000));
                    string sapOrderDate = DateTime.UtcNow.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
                    q["lastSapOrderNumber"] = sapOrderNo;
                    q["lastSapOrderDate"] = sapOrderDate;

                    var opp = FindByKey(opps, "opportunityId", GetStr(q, "opportunityId"));
                    if (opp != null)
                    {
                        opp["stage"] = "Project In Progress";
                        opp["probability"] = 100;
                        opp["daysSinceLastOrder"] = 0;
                    }

                    AppendAudit(actor, persona, "cpq.order.placed", qid, sapOrderNo + " (" + unitsPlaced + " units)");
                    RunOsqPipelineInternal(actor, persona, null);
                }
                else if (action == "osq.pipeline.run")
                {
                    RunOsqPipelineInternal(actor, persona, payload);
                }
                else if (action == "heuristics.update")
                {
                    var hc = EnsureHeuristicsConfig();
                    string preset = GetStr(payload, "preset", GetStr(payload, "activePreset"));
                    if (!string.IsNullOrEmpty(preset))
                    {
                        ApplyHeuristicsPreset(hc, preset);
                    }
                    string[] secKeys = { "slaAndTiming", "organizationAndMigration", "fulfillmentAndKitting", "forecastAndScb" };
                    foreach (string sk in secKeys)
                    {
                        var src = payload.ContainsKey(sk) ? (payload[sk] as Dictionary<string, object>) : null;
                        if (src != null)
                        {
                            var dst = EnsureDict(hc, sk);
                            foreach (var kv in src) dst[kv.Key] = kv.Value;
                        }
                    }
                    if (payload.ContainsKey("kittingDcNetwork") && payload["kittingDcNetwork"] != null)
                    {
                        hc["kittingDcNetwork"] = payload["kittingDcNetwork"];
                    }
                    hc["updatedAt"] = UtcNowIso();
                    hc["updatedBy"] = actor;
                    var evalRes = EvaluateHeuristicsOrder(payload);
                    AppendAudit(actor, persona, "heuristics.updated", GetStr(hc, "activePreset"), "Quote=" + GetStr(evalRes, "quoteId") + ", Lines=" + EnsureList(evalRes, "lineDecisions").Count);
                }
                else if (action == "heuristics.evaluate_order")
                {
                    var evalRes = EvaluateHeuristicsOrder(payload);
                    AppendAudit(actor, persona, "heuristics.evaluated", GetStr(evalRes, "quoteId"), "DC=" + GetStr(evalRes, "localDc") + "->" + GetStr(evalRes, "kittingDc"));
                }
                else if (action == "kitting.workflow.execute")
                {
                    string qid = GetStr(payload, "quoteId", GetStr(_relational, "selectedQuoteId", "ROF-DEMO-001"));
                    var q = FindByKey(quotes, "id", qid);
                    if (q == null) { httpStatus = 404; return ErrorObj("Quote not found: " + qid); }
                    if (payload.ContainsKey("parentKitSku")) q["parentKitSku"] = GetStr(payload, "parentKitSku", GetStr(q, "parentKitSku", "KIT-RENO-1BR"));
                    int newPQty = (int)Math.Max(1, GetNum(payload, "parentKitQty", GetNum(q, "parentKitQty", 10)));
                    int oldPQty = (int)Math.Max(1, GetNum(q, "parentKitQty", newPQty));
                    if (GetBool(payload, "scaleLinesByParentQty", false) && newPQty != oldPQty)
                    {
                        double ratio = (double)newPQty / (double)oldPQty;
                        foreach (object lObj in EnsureList(q, "lines"))
                        {
                            var ln = lObj as Dictionary<string, object>;
                            if (ln != null) ln["qty"] = (int)Math.Max(1, Math.Round(GetNum(ln, "qty", 1) * ratio));
                        }
                    }
                    q["parentKitQty"] = newPQty;
                    q["floorplanConverted"] = true;
                    q["edsValidated"] = GetBool(payload, "edsValidated", true);
                    q["outboundPrintValidated"] = GetBool(payload, "outboundPrintValidated", true);
                    if (payload.ContainsKey("unitNumber")) q["unitNumber"] = GetStr(payload, "unitNumber", "UNIT-101A");
                    if (payload.ContainsKey("localDc")) q["localDc"] = GetStr(payload, "localDc", "NC34").ToUpperInvariant();
                    if (payload.ContainsKey("orderToRddDays")) q["orderToRddDays"] = (int)GetNum(payload, "orderToRddDays", 9);
                    if (payload.ContainsKey("deliveryBlock")) q["deliveryBlock"] = GetStr(payload, "deliveryBlock", "ZR");
                    var evalRes = EvaluateHeuristicsOrder(payload);
                    var cnt = EnsureDict(evalRes, "summaryCounts");
                    q["zstockStatus"] = ((int)GetNum(cnt, "waitPreserveCount", 0) > 0) ? "FUTURE_KIT_PROTECTED" : "REVIEWED_OK";
                    AppendAudit(actor, persona, "kitting.workflow.executed", qid, "Parent=" + q["parentKitSku"] + "x" + newPQty + ", Unit=" + GetStr(q, "unitNumber") + ", ZSTOCK=" + q["zstockStatus"]);
                }
                else
                {
                    httpStatus = 400;
                    return ErrorObj("Unknown relational action: " + action);
                }

                int rev = (int)GetNum(_relational, "revision", 1) + 1;
                _relational["revision"] = rev;
                _relational["updatedAt"] = UtcNowIso();
                AtomicWrite(_relPath, _relational);
                if (!string.IsNullOrEmpty(_mirrorPath))
                {
                    try { AtomicWrite(_mirrorPath, _relational); } catch {}
                }
            }

            BroadcastSse("relational." + action);
            return BuildStateEnvelope();
        }

        private Dictionary<string, object> UpdateTemp(Dictionary<string, object> body, out int httpStatus)
        {
            httpStatus = 200;
            string action = GetStr(body, "action").Trim();
            var payload = body.ContainsKey("payload") && body["payload"] is Dictionary<string, object>
                ? (Dictionary<string, object>)body["payload"]
                : new Dictionary<string, object>();
            long now = NowEpoch();

            lock (_stateLock)
            {
                PruneTemp();
                if (action == "session.heartbeat")
                {
                    string sid = GetStr(payload, "sessionId");
                    var sessions = EnsureList(_temp, "activeSessions");
                    var next = new ArrayList();
                    foreach (object obj in sessions)
                    {
                        var s = obj as Dictionary<string, object>;
                        if (s != null && GetStr(s, "sessionId") != sid) next.Add(s);
                    }
                    next.Add(new Dictionary<string, object>
                    {
                        { "sessionId", sid },
                        { "userId", GetStr(payload, "userId", "User") },
                        { "persona", GetStr(payload, "persona", "RSR / Seller") },
                        { "activeTab", GetStr(payload, "activeTab", "tab-overview") },
                        { "focusedEntity", GetStr(payload, "focusedEntity", "ROF-DEMO-001") },
                        { "lastSeen", UtcNowIso() },
                        { "lastSeenEpoch", now }
                    });
                    _temp["activeSessions"] = next;
                }
                else if (action == "lock.acquire")
                {
                    string ekey = GetStr(payload, "entityKey");
                    string sid = GetStr(payload, "sessionId");
                    var locks = EnsureList(_temp, "entityLocks");
                    var existing = FindByKey(locks, "entityKey", ekey);
                    if (existing != null && GetStr(existing, "sessionId") != sid)
                    {
                        httpStatus = 409;
                        var conflictEnv = BuildStateEnvelope();
                        conflictEnv["ok"] = false;
                        conflictEnv["conflict"] = true;
                        conflictEnv["holder"] = existing;
                        return conflictEnv;
                    }
                    var next = new ArrayList();
                    foreach (object obj in locks)
                    {
                        var lk = obj as Dictionary<string, object>;
                        if (lk != null && GetStr(lk, "entityKey") != ekey) next.Add(lk);
                    }
                    next.Add(new Dictionary<string, object>
                    {
                        { "entityKey", ekey },
                        { "sessionId", sid },
                        { "userId", GetStr(payload, "userId", "User") },
                        { "persona", GetStr(payload, "persona", "RSR / Seller") },
                        { "action", GetStr(payload, "lockAction", "Editing") },
                        { "acquiredAt", UtcNowIso() },
                        { "expiresEpoch", now + LockTtlSeconds }
                    });
                    _temp["entityLocks"] = next;
                }
                else if (action == "lock.release")
                {
                    string ekey = GetStr(payload, "entityKey");
                    string sid = GetStr(payload, "sessionId");
                    var locks = EnsureList(_temp, "entityLocks");
                    var next = new ArrayList();
                    foreach (object obj in locks)
                    {
                        var lk = obj as Dictionary<string, object>;
                        if (lk == null) continue;
                        if (GetStr(lk, "entityKey") == ekey && (string.IsNullOrEmpty(sid) || GetStr(lk, "sessionId") == sid)) continue;
                        next.Add(lk);
                    }
                    _temp["entityLocks"] = next;
                }
                else if (action == "draft.update")
                {
                    string dkey = GetStr(payload, "draftKey");
                    string textVal = GetStr(payload, "text");
                    var drafts = EnsureDict(_temp, "sharedDrafts");
                    if (!string.IsNullOrEmpty(textVal.Trim()))
                    {
                        drafts[dkey] = new Dictionary<string, object>
                        {
                            { "draftKey", dkey },
                            { "userId", GetStr(payload, "userId", "User") },
                            { "persona", GetStr(payload, "persona", "Customer") },
                            { "text", textVal },
                            { "updatedAt", UtcNowIso() }
                        };
                    }
                    else if (drafts.ContainsKey(dkey))
                    {
                        drafts.Remove(dkey);
                    }
                }
                else if (action == "whatif.update")
                {
                    var wi = EnsureDict(_temp, "whatIfScratch");
                    foreach (var kv in payload) wi[kv.Key] = kv.Value;
                    wi["updatedAt"] = UtcNowIso();
                }
                else if (action == "chat.post")
                {
                    var feed = EnsureList(_temp, "liveChatFeed");
                    feed.Add(new Dictionary<string, object>
                    {
                        { "id", "MSG-" + NowEpoch() + "-" + Guid.NewGuid().ToString("N").Substring(0, 4) },
                        { "time", UtcNowIso() },
                        { "author", GetStr(payload, "author", "User") },
                        { "persona", GetStr(payload, "persona", "RSR / Seller") },
                        { "refId", GetStr(payload, "refId", "ROF-DEMO-001") },
                        { "mentions", payload.ContainsKey("mentions") ? payload["mentions"] : new ArrayList() },
                        { "text", GetStr(payload, "text") }
                    });
                    while (feed.Count > 250) feed.RemoveAt(0);
                }
                else
                {
                    httpStatus = 400;
                    return ErrorObj("Unknown temp action: " + action);
                }

                int trev = (int)GetNum(_temp, "revision", 1) + 1;
                _temp["revision"] = trev;
                _temp["updatedAt"] = UtcNowIso();
                AtomicWrite(_tempPath, _temp);
            }

            BroadcastSse("temp." + action);
            return BuildStateEnvelope();
        }

        private static Dictionary<string, object> ErrorObj(string message)
        {
            return new Dictionary<string, object> { { "ok", false }, { "error", message } };
        }

        public void Run()
        {
            var listener = new TcpListener(IPAddress.Parse(_host), _port);
            listener.Start();

            var keepAliveThread = new Thread(() =>
            {
                byte[] ping = Encoding.UTF8.GetBytes(": keepalive\n\n");
                while (_running)
                {
                    Thread.Sleep(12000);
                    PushRawToSseClients(ping);
                }
            });
            keepAliveThread.IsBackground = true;
            keepAliveThread.Start();

            while (_running)
            {
                TcpClient client = listener.AcceptTcpClient();
                ThreadPool.QueueUserWorkItem(_ => HandleClient(client));
            }
        }

        private void HandleClient(TcpClient client)
        {
            bool keepOpenForSse = false;
            try
            {
                client.ReceiveTimeout = 15000;
                client.SendTimeout = 15000;
                NetworkStream stream = client.GetStream();

                // Read HTTP headers
                var headerBuf = new List<byte>();
                byte[] single = new byte[1];
                int state = 0;
                while (headerBuf.Count < 65536)
                {
                    int n = stream.Read(single, 0, 1);
                    if (n <= 0) break;
                    byte b = single[0];
                    headerBuf.Add(b);
                    if (state == 0 && b == '\r') state = 1;
                    else if (state == 1 && b == '\n') state = 2;
                    else if (state == 2 && b == '\r') state = 3;
                    else if (state == 3 && b == '\n') break;
                    else state = 0;
                }
                if (headerBuf.Count == 0) return;

                string headerText = Encoding.UTF8.GetString(headerBuf.ToArray());
                string[] lines = headerText.Split(new[] { "\r\n" }, StringSplitOptions.None);
                string[] reqLine = lines[0].Split(' ');
                if (reqLine.Length < 2) return;
                string method = reqLine[0].ToUpperInvariant();
                string rawPath = reqLine[1].Split('?')[0].TrimEnd('/');
                if (string.IsNullOrEmpty(rawPath)) rawPath = "/";

                int contentLength = 0;
                for (int i = 1; i < lines.Length; i++)
                {
                    int colon = lines[i].IndexOf(':');
                    if (colon > 0)
                    {
                        string hName = lines[i].Substring(0, colon).Trim();
                        string hVal = lines[i].Substring(colon + 1).Trim();
                        if (hName.Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                        {
                            int.TryParse(hVal, out contentLength);
                        }
                    }
                }

                string bodyText = "";
                if (contentLength > 0 && contentLength < 10485760)
                {
                    byte[] bodyBytes = new byte[contentLength];
                    int readTotal = 0;
                    while (readTotal < contentLength)
                    {
                        int r = stream.Read(bodyBytes, readTotal, contentLength - readTotal);
                        if (r <= 0) break;
                        readTotal += r;
                    }
                    bodyText = Encoding.UTF8.GetString(bodyBytes, 0, readTotal);
                }

                if (method == "OPTIONS")
                {
                    WriteResponse(stream, 204, "text/plain", new byte[0]);
                    return;
                }

                if (method == "GET")
                {
                    if (rawPath == "/" || rawPath.Equals("/x_OSQ.html", StringComparison.OrdinalIgnoreCase) || rawPath.Equals("/Module.html", StringComparison.OrdinalIgnoreCase))
                    {
                        if (File.Exists(_htmlPath))
                        {
                            byte[] html = File.ReadAllBytes(_htmlPath);
                            WriteResponse(stream, 200, "text/html; charset=utf-8", html);
                        }
                        else
                        {
                            WriteJson(stream, 404, ErrorObj("HTML file not found: " + _htmlPath));
                        }
                    }
                    else if (rawPath.Equals("/crm", StringComparison.OrdinalIgnoreCase) || rawPath.Equals("/x_CRM.html", StringComparison.OrdinalIgnoreCase))
                    {
                        if (!string.IsNullOrEmpty(_crmHtmlPath) && File.Exists(_crmHtmlPath))
                        {
                            byte[] crmHtml = File.ReadAllBytes(_crmHtmlPath);
                            WriteResponse(stream, 200, "text/html; charset=utf-8", crmHtml);
                        }
                        else
                        {
                            WriteJson(stream, 404, ErrorObj("CRM HTML file not found: " + _crmHtmlPath));
                        }
                    }
                    else if (rawPath == "/health" || rawPath == "/health/live" || rawPath == "/health/ready")
                    {
                        var st = BuildStateEnvelope();
                        int sseCount;
                        lock (_sseLock) sseCount = _sseClients.Count;
                        WriteJson(stream, 200, new Dictionary<string, object>
                        {
                            { "status", "ok" },
                            { "service", "osq-forecast-engine" },
                            { "port", _port },
                            { "revision", st["revision"] },
                            { "tempRevision", st["tempRevision"] },
                            { "sseClients", sseCount },
                            { "activeSessions", EnsureList((Dictionary<string, object>)st["temp"], "activeSessions").Count }
                        });
                    }
                    else if (rawPath == "/api/v1/osq/state")
                    {
                        WriteJson(stream, 200, BuildStateEnvelope());
                    }
                    else if (rawPath == "/api/v1/osq/stream")
                    {
                        keepOpenForSse = true;
                        client.SendTimeout = 0;
                        string sseHeaders =
                            "HTTP/1.1 200 OK\r\n" +
                            "Content-Type: text/event-stream; charset=utf-8\r\n" +
                            "Cache-Control: no-cache\r\n" +
                            "Connection: keep-alive\r\n" +
                            "Access-Control-Allow-Origin: *\r\n\r\n";
                        byte[] hb = Encoding.UTF8.GetBytes(sseHeaders);
                        stream.Write(hb, 0, hb.Length);

                        var initPacket = NewSerializer().Serialize(new Dictionary<string, object>
                        {
                            { "type", "connected" },
                            { "state", BuildStateEnvelope() }
                        });
                        byte[] initBytes = Encoding.UTF8.GetBytes("event: sync\ndata: " + initPacket + "\n\n");
                        stream.Write(initBytes, 0, initBytes.Length);
                        stream.Flush();

                        var sseClient = new SseClient { Client = client, Stream = stream };
                        lock (_sseLock) _sseClients.Add(sseClient);
                    }
                    else
                    {
                        WriteJson(stream, 404, ErrorObj("Unknown GET route: " + rawPath));
                    }
                }
                else if (method == "POST")
                {
                    var body = string.IsNullOrWhiteSpace(bodyText)
                        ? new Dictionary<string, object>()
                        : NewSerializer().Deserialize<Dictionary<string, object>>(bodyText);
                    if (rawPath == "/api/v1/osq/mutate")
                    {
                        int status;
                        var res = MutateRelational(body, out status);
                        WriteJson(stream, status, res);
                    }
                    else if (rawPath == "/api/v1/osq/temp")
                    {
                        int status;
                        var res = UpdateTemp(body, out status);
                        WriteJson(stream, status, res);
                    }
                    else
                    {
                        WriteJson(stream, 404, ErrorObj("Unknown POST route: " + rawPath));
                    }
                }
            }
            catch (Exception ex)
            {
                if (!keepOpenForSse)
                {
                    try
                    {
                        WriteJson(client.GetStream(), 500, ErrorObj(ex.Message));
                    }
                    catch {}
                }
            }
            finally
            {
                if (!keepOpenForSse)
                {
                    try { client.Close(); } catch {}
                }
            }
        }

        private void WriteJson(NetworkStream stream, int status, Dictionary<string, object> obj)
        {
            byte[] body = Encoding.UTF8.GetBytes(NewSerializer().Serialize(obj));
            WriteResponse(stream, status, "application/json; charset=utf-8", body);
        }

        private void WriteResponse(NetworkStream stream, int status, string contentType, byte[] body)
        {
            string reason = status == 200 ? "OK" : (status == 204 ? "No Content" : (status == 400 ? "Bad Request" : (status == 404 ? "Not Found" : (status == 409 ? "Conflict" : "Internal Server Error"))));
            string headers =
                "HTTP/1.1 " + status + " " + reason + "\r\n" +
                "Content-Type: " + contentType + "\r\n" +
                "Content-Length: " + body.Length + "\r\n" +
                "Cache-Control: no-store\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
                "Access-Control-Allow-Headers: Content-Type, Authorization, X-Session-Id\r\n" +
                "Connection: close\r\n\r\n";
            byte[] hb = Encoding.UTF8.GetBytes(headers);
            stream.Write(hb, 0, hb.Length);
            if (body.Length > 0) stream.Write(body, 0, body.Length);
            stream.Flush();
        }
    }
}
'@

Add-Type -TypeDefinition $CSharpSource -ReferencedAssemblies 'System.Web.Extensions'
Write-Host "[LIVE] x_OSQ Live Network Engine + CRM listening on http://${HostIp}:${Port}" -ForegroundColor Green
Write-Host "  OSQ UI         : $HtmlPath" -ForegroundColor DarkGray
Write-Host "  CRM UI (/crm)  : $CrmHtmlPath" -ForegroundColor DarkGray
Write-Host "  Relational Tier: $RelationalPath" -ForegroundColor DarkGray
Write-Host "  Shared Temp    : $TempPath" -ForegroundColor DarkGray
$srv = New-Object OsqLiveNetwork.Server($HostIp, $Port, $HtmlPath, $CrmHtmlPath, $RelationalPath, $MirrorRelationalPath, $TempPath)
$srv.Run()
