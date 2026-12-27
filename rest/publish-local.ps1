param(
 [string]$BasePath,
 [string]$OneCBin,
 [int]$Port=8099
)
$ErrorActionPreference='Stop'
$log=Join-Path $PSScriptRoot 'publication-setup.log'
try {
 if(!$BasePath){$BasePath=Join-Path (Split-Path $PSScriptRoot -Parent) 'База'}
 $BasePath=(Resolve-Path -LiteralPath $BasePath).Path
 if(!(Test-Path -LiteralPath (Join-Path $BasePath '1Cv8.1CD'))){throw 'Database not found'}
 if(!$OneCBin){
  $candidates=@('F:\1с\8.3.14.1565\bin')
  foreach($programRoot in @($env:ProgramFiles,${env:ProgramFiles(x86)})){
   if($programRoot){$candidates+=@(Get-ChildItem (Join-Path $programRoot '1cv8') -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | ForEach-Object {Join-Path $_.FullName 'bin'})}
  }
  $OneCBin=$candidates | Where-Object {Test-Path -LiteralPath (Join-Path $_ 'wsisapi.dll')} | Select-Object -First 1
 }
 if(!$OneCBin){throw 'Install the 64-bit 1C web server extension and specify -OneCBin'}
 $features=@('IIS-WebServerRole','IIS-WebServer','IIS-CommonHttpFeatures','IIS-DefaultDocument','IIS-StaticContent','IIS-ISAPIExtensions','IIS-ISAPIFilter','IIS-ManagementConsole')
 foreach($feature in $features){
  if((Get-WindowsOptionalFeature -Online -FeatureName $feature).State -ne 'Enabled'){
   Enable-WindowsOptionalFeature -Online -FeatureName $feature -All -NoRestart | Out-Null
  }
 }
 $dll=Join-Path $OneCBin 'wsisapi.dll'
 $publication=Join-Path $PSScriptRoot 'publication';$webroot=Join-Path $PSScriptRoot 'webroot'
 New-Item -ItemType Directory -Force -Path $publication,$webroot | Out-Null
 Add-Type -Path "$env:windir\System32\inetsrv\Microsoft.Web.Administration.dll"
 $manager=New-Object Microsoft.Web.Administration.ServerManager
 $poolName='CourseworkAPI';$siteName='CourseworkAPI'
 $pool=$manager.ApplicationPools[$poolName];if(!$pool){$pool=$manager.ApplicationPools.Add($poolName)}
 $pool.ManagedRuntimeVersion='';$pool.Enable32BitAppOnWin64=$false;$pool.ProcessModel.LoadUserProfile=$true
 $site=$manager.Sites[$siteName]
 if(!$site){$site=$manager.Sites.Add($siteName,'http',"127.0.0.1:${Port}:",$webroot)}
 $site.Applications['/'].ApplicationPoolName=$poolName
 $application=$site.Applications['/coursework'];if(!$application){$application=$site.Applications.Add('/coursework',$publication)}
 $application.ApplicationPoolName=$poolName;$application.VirtualDirectories['/'].PhysicalPath=$publication
 $config=$manager.GetApplicationHostConfiguration();$location="$siteName/coursework"
 $handlers=$config.GetSection('system.webServer/handlers',$location).GetCollection()
 $handler=$null;foreach($h in $handlers){if($h['name'] -eq '1C-Coursework'){$handler=$h}}
 if(!$handler){$handler=$handlers.CreateElement('add');$handler['name']='1C-Coursework';$handler['path']='*';$handler['verb']='*';$handlers.Add($handler)}
 $handler['path']='*'
 $handler['verb']='*'
 $handler['modules']='IsapiModule'
 $handler['scriptProcessor']=[string]$dll
 $handler['resourceType']='Unspecified'
 $handler['requireAccess']='None'
 $anonymous=$config.GetSection('system.webServer/security/authentication/anonymousAuthentication',$location);$anonymous['enabled']=$true;$anonymous['userName']=''
 $restrictions=$config.GetSection('system.webServer/security/isapiCgiRestriction').GetCollection();$found=$false
 foreach($r in $restrictions){if($r['path'] -eq $dll){$r['allowed']=$true;$found=$true}}
 if(!$found){$r=$restrictions.CreateElement('add');$r['path']=$dll;$r['allowed']=$true;$r['description']='1C coursework REST';$restrictions.Add($r)}
 $manager.CommitChanges()
 $document=New-Object System.Xml.XmlDocument
 $document.LoadXml('<?xml version="1.0" encoding="UTF-8"?><point xmlns="http://v8.1c.ru/8.2/virtual-resource-system" base="/coursework" ib=""><ws pointEnableCommon="false"/><httpServices publishByDefault="false"><service name="УчебныйAPI" rootUrl="academic" enable="true"/></httpServices></point>')
 $document.DocumentElement.SetAttribute('ib',('File="'+$BasePath+'";Locale="ru_RU";'))
 $document.Save((Join-Path $publication 'default.vrd'))
 [IO.File]::WriteAllText((Join-Path $publication 'web.config'),'<?xml version="1.0" encoding="UTF-8"?><configuration/>',[Text.UTF8Encoding]::new($false))
 & icacls.exe $BasePath /grant "IIS AppPool\${poolName}:(OI)(CI)M" /T /Q | Out-Null
 if($LASTEXITCODE -ne 0){throw 'Could not grant database folder access'}
 & icacls.exe $PSScriptRoot /grant "IIS AppPool\${poolName}:(OI)(CI)RX" /T /Q | Out-Null
 if($LASTEXITCODE -ne 0){throw 'Could not grant publication folder access'}
 Start-Service W3SVC
 if($site.State -ne 'Started'){$site.Start() | Out-Null}
 try {Invoke-WebRequest "http://127.0.0.1:$Port/coursework/hs/academic/v1/status" -UseBasicParsing -TimeoutSec 10 | Out-Null}catch{}
 $sid=([Security.Principal.NTAccount]::new('IIS APPPOOL',$poolName)).Translate([Security.Principal.SecurityIdentifier]).Value
 $cultureKey='Registry::HKEY_USERS\'+$sid+'\Control Panel\International'
 if(Test-Path $cultureKey){Set-ItemProperty $cultureKey -Name LocaleName -Value 'ru-RU';Set-ItemProperty $cultureKey -Name Locale -Value '00000419'}
 $pool.Recycle()
 "SUCCESS http://127.0.0.1:$Port/coursework/hs/academic/v1/status`r`nBase: $BasePath" | Out-File $log -Encoding utf8
} catch {($_ | Format-List * -Force | Out-String) | Out-File $log -Encoding utf8;throw}



