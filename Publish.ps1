[CmdletBinding()]
param(
    [ValidateSet('private', 'public')]
    [string]$Visibility = 'private'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repositoryOwner = 'GodRayine'
$repositoryName = 'russian-writing-rules-skill'
$repositoryFullName = "$repositoryOwner/$repositoryName"
$repositoryRoot = $PSScriptRoot
$expectedHttpsRemote = "https://github.com/$repositoryFullName.git"
$expectedSshRemote = "git@github.com:$repositoryFullName.git"

foreach ($requiredCommand in @('git', 'gh')) {
    if (-not (Get-Command $requiredCommand -ErrorAction SilentlyContinue)) {
        throw "Required command is unavailable: $requiredCommand"
    }
}

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable failed with exit code $LASTEXITCODE. No automatic retry was made."
    }
}

$localCommit = & git -C $repositoryRoot rev-parse --verify HEAD
if ($LASTEXITCODE -ne 0) {
    throw 'The local repository must contain a validated commit before publication.'
}
$workingChanges = & git -C $repositoryRoot status --porcelain
if ($LASTEXITCODE -ne 0 -or $workingChanges) {
    throw 'Commit or otherwise resolve local changes before publication.'
}

# Check connectivity and the active account before any remote mutation.
$activeLogin = & gh api user --jq '.login'
if ($LASTEXITCODE -ne 0) {
    throw 'GitHub connection or authentication failed. No repository was created by this invocation.'
}
if ($activeLogin.Trim() -ne $repositoryOwner) {
    throw "The active account must be $repositoryOwner. No repository was created."
}

# A missing remote is normal for a new repository. Avoid sending the expected
# git error through PowerShell 5.1's terminating NativeCommandError handling.
$remoteNames = @(& git -C $repositoryRoot remote)
if ($LASTEXITCODE -ne 0) {
    throw 'Could not list Git remotes. No repository was created.'
}
if ($remoteNames -notcontains 'origin') {
    Invoke-Checked -Executable 'gh' -Arguments @(
        'repo', 'create', $repositoryFullName, "--$Visibility",
        '--description', 'Russian spelling, punctuation and syntax skill with official academic references',
        '--source', $repositoryRoot, '--remote', 'origin', '--push'
    )
}
else {
    $originRemote = & git -C $repositoryRoot remote get-url origin
    if ($LASTEXITCODE -ne 0 -or -not $originRemote) {
        throw 'Could not read the origin remote. Nothing was pushed.'
    }
    if ($originRemote.Trim() -notin @($expectedHttpsRemote, $expectedSshRemote)) {
        throw 'The origin remote differs from the intended repository. It was not changed.'
    }
    $confirmedName = & gh api "repos/$repositoryFullName" --jq '.full_name'
    if ($LASTEXITCODE -ne 0 -or $confirmedName.Trim() -ne $repositoryFullName) {
        throw 'Could not verify the intended repository. Nothing was pushed.'
    }
    $remoteHead = & git -C $repositoryRoot ls-remote --heads origin refs/heads/main
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not read the remote branch. Nothing was pushed.'
    }
    if ($remoteHead) {
        $remoteCommit = ($remoteHead -split '\s+')[0]
        if ($remoteCommit -ne $localCommit.Trim()) {
            Invoke-Checked -Executable 'git' -Arguments @(
                '-C', $repositoryRoot, 'fetch', '--no-tags', 'origin',
                'refs/heads/main:refs/remotes/origin/main'
            )
            $fetchedRemote = & git -C $repositoryRoot rev-parse --verify refs/remotes/origin/main
            if ($LASTEXITCODE -ne 0) {
                throw 'Could not verify the fetched branch. Nothing was pushed.'
            }
            & git -C $repositoryRoot merge-base --is-ancestor $fetchedRemote.Trim() $localCommit.Trim()
            if ($LASTEXITCODE -ne 0) {
                throw 'Remote changes are not included locally. Review and reconcile them before publishing; force-push is disabled.'
            }
            Invoke-Checked -Executable 'git' -Arguments @('-C', $repositoryRoot, 'push', '-u', 'origin', 'main')
        }
    }
    else {
        Invoke-Checked -Executable 'git' -Arguments @('-C', $repositoryRoot, 'push', '-u', 'origin', 'main')
    }
}

$verifiedCommit = & gh api "repos/$repositoryFullName/commits/main" --jq '.sha'
if ($LASTEXITCODE -ne 0 -or $verifiedCommit.Trim() -ne $localCommit.Trim()) {
    throw 'The publication could not be verified. Inspect the repository before retrying.'
}
Write-Output "Verified: https://github.com/$repositoryFullName"
Write-Output "Commit: $($localCommit.Trim())"
