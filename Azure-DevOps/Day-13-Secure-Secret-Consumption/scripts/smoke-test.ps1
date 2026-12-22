$ErrorActionPreference = 'Stop'

$baseUrl = $env:API_BASE_URL
$username = $env:API_USERNAME
$password = $env:APP_PASSWORD
$healthPath = $env:API_HEALTH_PATH

if ([string]::IsNullOrWhiteSpace($baseUrl) -or
    [string]::IsNullOrWhiteSpace($username) -or
    [string]::IsNullOrWhiteSpace($password) -or
    [string]::IsNullOrWhiteSpace($healthPath)) {
    throw 'One or more required smoke-test settings are missing.'
}

$parsedBaseUrl = $null
if (-not [Uri]::TryCreate($baseUrl, [UriKind]::Absolute, [ref]$parsedBaseUrl) -or
    $parsedBaseUrl.Scheme -ne 'https') {
    throw 'API_BASE_URL must be an absolute HTTPS URL.'
}

$uri = [Uri]::new($parsedBaseUrl, $healthPath)
$securePassword = ConvertTo-SecureString $password -AsPlainText -Force
$credential = [PSCredential]::new($username, $securePassword)

try {
    $request = @{
        Uri = $uri
        Method = 'Get'
        Authentication = 'Basic'
        Credential = $credential
        TimeoutSec = 20
        ErrorAction = 'Stop'
    }
    $response = Invoke-WebRequest @request

    if ($response.StatusCode -lt 200 -or $response.StatusCode -ge 300) {
        throw "Smoke test returned HTTP status $($response.StatusCode)."
    }

    Write-Host "Authenticated API smoke test passed (HTTP $($response.StatusCode))."
}
catch {
    $statusCode = $null
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
        $statusCode = [int]$_.Exception.Response.StatusCode
    }

    if ($statusCode) {
        throw "Authenticated API smoke test failed (HTTP $statusCode). Response details were not written to the log."
    }

    throw 'Authenticated API smoke test failed. Check endpoint connectivity and pipeline configuration; response details were not written to the log.'
}
finally {
    $credential = $null
    $securePassword = $null
    $password = $null
}
