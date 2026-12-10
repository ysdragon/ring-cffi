/*
	Ring CFFI Library Install Script
	------------------------------------
	Downloads the release binary matching the current platform and installs it.
	One script for Windows, Linux (glibc/musl), macOS and FreeBSD.
*/

load "stdlibcore.ring"
load "libcurl.ring"
load "src/utils/json.ring"
load "src/utils/color.ring"

# ============================================================================
# Constants
# ============================================================================

C_PRETTY_NAME      = "Ring CFFI"
C_PACKAGE_NAME     = "ring-cffi"
C_NEW_PACKAGE_NAME = "cffi"
C_LIB_NAME         = "ring_" + C_NEW_PACKAGE_NAME
C_SAMPLES_DIR      = "Using" + upper(C_NEW_PACKAGE_NAME)
C_REPO_USER        = "ysdragon"
C_REPO_NAME        = "ring-cffi"

# ============================================================================
# Main Entry Point
# ============================================================================

func main
	new Installer()

# ============================================================================
# Installer Class
# ============================================================================

class Installer

	# Platform configuration
	cOSName    = ""
	cArchName  = ""
	cLibPrefix = ""
	cLibExt    = ""
	cPathSep   = "/"
	lIsMusl    = false

	# Paths
	cPackagePath  = ""
	cLibPath      = ""
	cSamplesPath  = ""
	cExamplesPath = ""

	# Release selection
	cReleaseTag = ""
	cAssetName  = ""

	func init
		if not detectPlatform()
			return
		ok

		if not detectArchitecture()
			return
		ok

		initializePaths()

		if not downloadLibrary()
			return
		ok

		performInstallation()

	# ========================================================================
	# Platform Detection
	# ========================================================================

	func detectPlatform
		if isWindows()
			configurePlatform("windows", "", ".dll", "\\")
		but isLinux()
			configurePlatform("linux", "lib", ".so", "/")
			detectMusl()
		but isFreeBSD()
			configurePlatform("freebsd", "lib", ".so", "/")
		but isMacOSX()
			configurePlatform("macos", "lib", ".dylib", "/")
		else
			logError("Unsupported operating system detected!")
			return false
		ok
		return true

	func detectMusl
		cOutput = systemCmd("sh -c 'ldd 2>&1'")
		if substr(cOutput, "musl") > 0
			lIsMusl = true
		ok

	func configurePlatform osName, libPrefix, libExt, pathSep
		cOSName    = osName
		cLibPrefix = libPrefix
		cLibExt    = libExt
		cPathSep   = pathSep

	func detectArchitecture
		cArchName = getarch()

		switch cArchName
			on "x86"
				cArchName = "i386"
			on "x64"
				cArchName = "amd64"
			on "arm64"
				cArchName = "arm64"
			other
				logError("Unsupported architecture: " + cArchName)
				return false
		off

		return true

	func initializePaths
		cPackagePath = buildPath([
			exefolder(), "..", "tools", "ringpm", "packages", C_PACKAGE_NAME
		])

		cExamplesPath = buildPath([cPackagePath, "examples"])
		cSamplesPath  = buildPath([exefolder(), "..", "samples", C_SAMPLES_DIR])

	# ========================================================================
	# Release Download
	# ========================================================================

	func downloadLibrary
		cReleaseTag = sysget("RING_CFFI_RELEASE_TAG")

		cApiUrl = "https://api.github.com/repos/" + C_REPO_USER + "/" +
				  C_REPO_NAME + "/releases/latest"
		if cReleaseTag != ""
			cApiUrl = "https://api.github.com/repos/" + C_REPO_USER + "/" +
					  C_REPO_NAME + "/releases/tags/" + cReleaseTag
			logInfo("Using release tag: " + cReleaseTag)
		ok

		logInfo("Detected System: " + cOSName + "-" + cArchName)
		if lIsMusl
			logInfo("Detected musl libc environment")
		ok

		logStep("Fetching release info from GitHub...")

		curl = curl_easy_init()
		curl_easy_setopt(curl, CURLOPT_URL, cApiUrl)
		curl_easy_setopt(curl, CURLOPT_USERAGENT, "Ring CFFI Installer")
		curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1)
		if cOSName = "windows"
			curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 0)
		ok
		cJsonResponse = curl_easy_perform_silent(curl)
		curl_easy_cleanup(curl)

		oResponse = NULL
		aAssets = []
		if len(cJsonResponse) >= 10
			try
				oResponse = json_parse(cJsonResponse)
			catch
				oResponse = NULL
			done
			if not json_isobject(oResponse)
				oResponse = NULL
			else
				aAssets = oResponse.getValue("assets")
			ok
		ok

		# /releases/latest excludes pre-releases and 404s until 1.0 is published.
		# Fall back to the newest release (including pre-releases) while previewing.
		if (isNull(oResponse) or len(aAssets) = 0) and cReleaseTag = ""
			logWarning("No stable release found, trying the latest pre-release...")
			cAllUrl = "https://api.github.com/repos/" + C_REPO_USER + "/" +
					  C_REPO_NAME + "/releases"
			curl = curl_easy_init()
			curl_easy_setopt(curl, CURLOPT_URL, cAllUrl)
			curl_easy_setopt(curl, CURLOPT_USERAGENT, "Ring CFFI Installer")
			curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1)
			if cOSName = "windows"
				curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 0)
			ok
			cAllJson = curl_easy_perform_silent(curl)
			curl_easy_cleanup(curl)

			if len(cAllJson) >= 10
				try
					aReleases = json_parse(cAllJson)
				catch
					aReleases = []
				done
				if isList(aReleases) and len(aReleases) > 0
					oResponse = aReleases[1]
					if json_isobject(oResponse)
						aAssets = oResponse.getValue("assets")
					else
						oResponse = NULL
					ok
				ok
			ok
		ok

		if isNull(oResponse)
			return failInstall("Failed to retrieve release information.")
		ok

		if len(aAssets) = 0
			return failInstall("No assets found in the selected release.")
		ok

		cTargetSearch = cOSName + "-" + cArchName
		if lIsMusl
			cTargetSearch = "linux-musl-" + cArchName
		ok

		cDownloadUrl = ""
		for asset in aAssets
			cName = asset.getValue("name")
			if substr(cName, cTargetSearch) = 0
				loop
			ok
			cAssetName  = cName
			cDownloadUrl = asset.getValue("browser_download_url")
			exit
		next

		if isNull(cDownloadUrl)
			return failInstall("No release asset found for " + cTargetSearch)
		ok

		logInfo("Downloading from: " + cDownloadUrl)

		curl = curl_easy_init()
		curl_easy_setopt(curl, CURLOPT_URL, cDownloadUrl)
		curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 1)
		curl_easy_setopt(curl, CURLOPT_USERAGENT, "Ring CFFI Installer")
		curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 1)
		if cOSName = "windows"
			curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 0)
		ok
		cContent = curl_easy_perform_silent(curl)
		curl_easy_cleanup(curl)

		if len(cContent) = 0
			return failInstall("Download failed (empty response).")
		ok

		cLibPath = buildPath([cPackagePath, cLibPrefix + C_LIB_NAME + cLibExt])
		write(cLibPath, cContent)

		if not fexists(cLibPath)
			return failInstall("Download failed (write error).")
		ok

		if cOSName != "windows"
			systemSilent('chmod +x "' + cLibPath + '"')
		ok

		logSuccess("Downloaded " + cAssetName)
		return true

	func failInstall cMessage
		logError(cMessage)
		shutdown(1)
		return false

	# ========================================================================
	# Installation
	# ========================================================================

	func performInstallation
		logHeader("Installing " + C_PRETTY_NAME)

		try
			logStep("Installing library for " + cOSName + "-" + cArchName + "...")
			installLibrary()
			logSuccess("Library installed")

			logStep("Copying examples...")
			copyExamples()
			logSuccess("Examples copied")

			logStep("Updating Ring configuration...")
			updateRingConfig()
			logSuccess("Configuration updated")

			logStep("Setting up Ring2EXE...")
			setupRing2EXE()
			logSuccess("Ring2EXE configured")

			showSuccessMessage()
		catch
			logError("Failed to install " + C_PRETTY_NAME + "! Details: " + cCatchError)
		done

	func installLibrary
		if isWindows()
			installWindowsLibrary()
		else
			installUnixLibrary()
		ok

	func installWindowsLibrary
		systemSilent('copy /y "' + cLibPath + '" "' + exefolder() + '"')

	func installUnixLibrary
		cRingLibDir = buildPath([exefolder(), "..", "lib"])

		if isFreeBSD() or isMacOSX()
			cSystemLibDir = "/usr/local/lib"
		else
			cSystemLibDir = "/usr/lib"
		ok

		system('ln -sf "' + cLibPath + '" "' + cRingLibDir + '"')

		cLinkCmd = 'ln -sf "' + cLibPath + '" "' + cSystemLibDir + '"'
		system(buildElevatedCommand(cLinkCmd))

	# ========================================================================
	# Configuration & Examples
	# ========================================================================

	func copyExamples
		cOriginalDir = currentdir()

		ensureDirectory(buildPath([exefolder(), "..", "samples"]))
		makeDir(cSamplesPath)
		chdir(cSamplesPath)

		aItems = dir(cExamplesPath)
		if aItems = NULL
			chdir(cOriginalDir)
			return
		ok

		for item in aItems
			cSourcePath = cExamplesPath + cPathSep
			if item[2]
				OSCopyFolder(cSourcePath, item[1])
			else
				OSCopyFile(cSourcePath + item[1])
			ok
		next

		chdir(cOriginalDir)

	func updateRingConfig
		cOldConfigPath = buildPath([exefolder(), C_PACKAGE_NAME + ".ring"])

		if fexists(cOldConfigPath)
			remove(cOldConfigPath)
		ok

		cLoadDir = buildPath([exefolder(), "load"])
		ensureDirectory(cLoadDir)

		cNewConfigPath = buildPath([cLoadDir, C_NEW_PACKAGE_NAME + ".ring"])
		cLoadStatement = 'load "../../tools/ringpm/packages/' + C_PACKAGE_NAME + '/lib.ring"'
		write(cNewConfigPath, cLoadStatement)

	func setupRing2EXE
		cLibsDir = buildPath([exefolder(), "..", "tools", "ring2exe", "libs"])

		if not direxists(cLibsDir)
			return
		ok

		cConfigPath = buildPath([cLibsDir, C_NEW_PACKAGE_NAME + ".ring"])
		write(cConfigPath, generateRing2EXEConfig())

	func generateRing2EXEConfig
		return 'aLibrary = [
	:name         = :' + C_NEW_PACKAGE_NAME + ',
	:title        = "' + C_PRETTY_NAME + '",
	:windowsfiles = ["' + C_LIB_NAME + '.dll"],
	:linuxfiles   = ["lib' + C_LIB_NAME + '.so"],
	:macosxfiles  = ["lib' + C_LIB_NAME + '.dylib"],
	:freebsdfiles = ["lib' + C_LIB_NAME + '.so"],
	:ubuntudep    = "",
	:fedoradep    = "",
	:macosxdep    = ""
]'

	func showSuccessMessage
		? ""
		logSuccess(C_PRETTY_NAME + " installed successfully!")
		? ""
		logInfo("Samples: " + cSamplesPath)
		logInfo("Examples: " + cExamplesPath)
		? ""

	# ========================================================================
	# Utility Methods
	# ========================================================================

	func buildPath aComponents
		cResult = ""
		nCount  = len(aComponents)

		for i = 1 to nCount
			cResult += aComponents[i]
			if i < nCount
				cResult += cPathSep
			ok
		next

		return cResult

	func ensureDirectory cPath
		if not direxists(cPath)
			makeDir(cPath)
		ok

	func buildElevatedCommand baseCmd
		return 'which sudo >/dev/null 2>&1 && sudo ' + baseCmd +
			   ' || (which doas >/dev/null 2>&1 && doas ' + baseCmd +
			   ' || ' + baseCmd + ')'
