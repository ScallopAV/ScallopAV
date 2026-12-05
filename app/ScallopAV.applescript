use AppleScript version "2.5"
use framework "Foundation"
use framework "AppKit"
use scripting additions

property theWindow : missing value
property scanButtons : {}
property stopButton : missing value
property reportButton : missing value
property copyButton : missing value
property spinner : missing value
property statusLabel : missing value
property targetLabel : missing value
property countsLabel : missing value
property currentLabel : missing value
property resultsView : missing value
property scanTask : missing value
property pollTimer : missing value

property statusPath : ""
property reportPath : ""
property startDate : missing value
property runningTool : false
property doneMessage : ""
property failMessage : ""
property stoppedMessage : ""
property quarantineButton : missing value
property deleteButton : missing value
property infectedPaths : {}
property includeBox : missing value
property restoreButton : missing value
property autoBox : missing value
property definitionsLabel : missing value
property pendingScan : {}
property updateNote : ""
-- Which ClamAV is in use, from install_info.pl. Paths are "" when not found.
property clamPath : ""
property freshPath : ""
property installSummary : ""
property clamVersion : ""
property errorPath : ""
-- Text kept above a task's output, such as the welcome text when setup starts at launch.
property toolIntro : ""
-- True while setup.pl runs, so that a scan waiting for it starts only if setup succeeded.
property setupActive : false
property definitionsPath : ""
property configPath : ""

-- ClamAV itself warns when definitions are more than seven days old.
property warningDays : 7
property stopRequested : false
property shownReport : ""

on run
	set isNew to theWindow is missing value
	if isNew then buildWindow()
	showWindow()
	if isNew then prepareAtLaunch()
end run

on reopen
	set isNew to theWindow is missing value
	if isNew then buildWindow()
	showWindow()
	if isNew then prepareAtLaunch()
end reopen

on prepareAtLaunch()
	addSetupMenuItem()
	refreshInstall()
	showDefinitionsAge()
	set state to checkSetup(true)
	set welcome to (resultsView's |string|()) as text
	if clamPath is "" then
		-- Nothing to scan with: offer to install everything.
		if offerSetup({}) then set toolIntro to welcome
	else if freshPath is not "" and item 1 of definitionsAge() < 0 then
		-- ClamAV is installed but there are no definitions: download them without asking.
		runUpdate()
		set toolIntro to welcome
	else if state is "RECOMMEND-SWITCH" then
		-- Asked once; the advice stays in the results box at each launch until the switch.
		set prefs to current application's NSUserDefaults's standardUserDefaults()
		if not ((prefs's boolForKey:"askedSwitch") as boolean) then
			prefs's setBool:true forKey:"askedSwitch"
			activate
			set answer to display dialog "ClamAV from the clamav.net installer is installed, and ScallopAV can use it." & return & return & "On Apple silicon, ScallopAV recommends ClamAV from Homebrew instead: it is built for your Mac, Homebrew keeps it up to date, and its installer does not need Rosetta." & return & return & "ScallopAV can install Homebrew and ClamAV for you now. You can also do it later: choose ScallopAV > Set Up ClamAV… in the menu bar." buttons {"Not Now", "Switch to Homebrew"} default button "Switch to Homebrew" with icon note
			if button returned of answer is "Switch to Homebrew" then
				set pendingScan to {}
				startSetup()
				set toolIntro to welcome
			end if
		end if
	end if
end prepareAtLaunch

-- Adds "Set Up ClamAV…" to the ScallopAV menu in the menu bar, for repairs and later switches.
on addSetupMenuItem()
	set ca to current application
	set mainMenu to ca's NSApp's mainMenu()
	if mainMenu is missing value then return
	if (mainMenu's numberOfItems()) as integer < 1 then return
	set appMenu to (mainMenu's itemAtIndex:0)'s submenu()
	if appMenu is missing value then return
	if ((appMenu's indexOfItemWithTitle:"Set Up ClamAV…") as integer) ≥ 0 then return
	set setupItem to ca's NSMenuItem's alloc()'s initWithTitle:"Set Up ClamAV…" action:"runSetup:" keyEquivalent:""
	setupItem's setTarget:me
	set menuIndex to 1
	if (appMenu's numberOfItems()) as integer < 1 then set menuIndex to 0
	appMenu's insertItem:setupItem atIndex:menuIndex
	appMenu's insertItem:(ca's NSMenuItem's separatorItem()) atIndex:(menuIndex + 1)
end addSetupMenuItem

-- Asks once before installing software, then runs setup. A scan in pendingScan starts after
-- a successful setup. Returns true if setup started.
on offerSetup(pending)
	if pending is {} then
		set afterText to ""
	else
		set afterText to " Your scan starts when it is done."
	end if
	activate
	set answer to display dialog "ScallopAV needs ClamAV, the free antivirus engine it uses to scan. Install it now?" & return & return & "ScallopAV downloads it from the official project and shows each step as it happens. Apple's Installer may ask for an administrator password. This can take several minutes." & afterText buttons {"Not Now", "Install"} default button "Install" with icon note
	if button returned of answer is not "Install" then
		statusLabel's setStringValue:"ClamAV is needed to scan. Choose ScallopAV > Set Up ClamAV… when you are ready."
		return false
	end if
	set pendingScan to pending
	startSetup()
	return true
end offerSetup

on idle
	return 3600
end idle

on quit
	if isScanning() then
		activate
		set answer to display dialog "A scan or update is still running. Stop it and quit?" buttons {"Keep Running", "Stop and Quit"} default button 1 with icon caution
		if button returned of answer is "Keep Running" then return
		scanTask's terminate()
	end if
	if pollTimer is not missing value then pollTimer's invalidate()
	-- Cocoa objects cannot be saved back into the script, so drop them first.
	set {theWindow, scanButtons, stopButton, reportButton, spinner} to {missing value, {}, missing value, missing value, missing value}
	set {statusLabel, targetLabel, countsLabel, currentLabel, resultsView} to {missing value, missing value, missing value, missing value, missing value}
	set {scanTask, pollTimer, startDate, copyButton} to {missing value, missing value, missing value, missing value}
	set {quarantineButton, deleteButton, infectedPaths, includeBox} to {missing value, missing value, {}, missing value}
	-- Applets save their properties on quit, so clear anything naming the user's files.
	set {statusPath, reportPath, shownReport, doneMessage, failMessage, stoppedMessage, updateNote, errorPath} to {"", "", "", "", "", "", "", ""}
	set pendingScan to {}
	set {restoreButton, autoBox, definitionsLabel} to {missing value, missing value, missing value}
	set {clamPath, freshPath, installSummary, definitionsPath, configPath, clamVersion, toolIntro} to {"", "", "", "", "", "", ""}
	continue quit
end quit

-- First launch ------------------------------------------------------------

-- Creates the app's folders, and shows instructions on first launch or while anything is missing.
-- atLaunch is false when called because a scan or an update needs it.
-- Returns "READY", "MISSING", "RECOMMEND-SWITCH" (use Homebrew instead of the clamav.net
-- copy), "RECOMMEND-REMOVE" (remove the clamav.net copy), or "" when there was nothing to show.
on checkSetup(atLaunch)
	set checker to POSIX path of (path to resource "setup_check.pl")
	try
		set output to do shell script "/usr/bin/perl " & quoted form of checker & " " & quoted form of homeFolder() without altering line endings
	on error errorText
		statusLabel's setStringValue:"❌ The setup check failed. See the details below."
		resultsView's setString:errorText
		return ""
	end try
	if output is "" then return ""
	set state to paragraph 1 of output
	set body to text ((length of state) + 2) thru -1 of output
	if atLaunch then
		set greeting to "Welcome to ScallopAV. "
	else
		set greeting to ""
	end if
	if state is "READY" then
		statusLabel's setStringValue:(greeting & "You are ready to scan.")
	else if state is "RECOMMEND-SWITCH" then
		statusLabel's setStringValue:(greeting & "Ready to scan. Homebrew's ClamAV is recommended: see below.")
	else if state is "RECOMMEND-REMOVE" then
		statusLabel's setStringValue:(greeting & "Ready to scan. The old copy of ClamAV can be removed: see below.")
	else
		statusLabel's setStringValue:(greeting & "Setup is needed: see below.")
	end if
	set shownReport to ""
	resultsView's setString:body
	copyButton's setEnabled:true
	return state
end checkSetup

on homeFolder()
	return text 1 thru -2 of (POSIX path of (path to home folder))
end homeFolder

-- ClamAV installation ---------------------------------------------------------

-- Finds the ClamAV to use: Homebrew if installed, otherwise one from the clamav.net installer.
on refreshInstall()
	set helper to POSIX path of (path to resource "install_info.pl")
	try
		set info to do shell script "/usr/bin/perl " & quoted form of helper & " " & quoted form of homeFolder()
	on error
		set info to ""
	end try
	set clamPath to valueFor("clamscan", info)
	set freshPath to valueFor("freshclam", info)
	set definitionsPath to valueFor("definitions", info)
	set configPath to valueFor("config", info)
	set clamVersion to valueFor("version", info)
	if clamPath is "" then
		set installSummary to ""
	else
		set installSummary to "ClamAV " & clamVersion & " (" & valueFor("label", info) & ")"
	end if
end refreshInstall

-- Setup ---------------------------------------------------------------------

on runSetup:sender
	if isScanning() then return
	try
		display dialog "Set Up ClamAV checks what ScallopAV needs and installs anything missing:" & return & return & "•  ClamAV. On Apple silicon Macs with macOS 15 or later it comes from Homebrew, which is installed first if needed. On other Macs the official ClamAV installer is used." & return & "•  The latest virus definitions." & return & return & "Installers are downloaded from the official projects and opened only if Apple confirms who made them. Apple's Installer will ask for an administrator password. Setup can take several minutes." buttons {"Cancel", "Set Up"} default button "Set Up" cancel button "Cancel" with icon note
	on error number -128
		return
	end try
	set pendingScan to {}
	startSetup()
end runSetup:

on startSetup()
	set ca to current application
	if isScanning() then return
	set updateNote to ""
	set infectedPaths to {}
	set setupActive to true
	set reportPath to logFolder() & "/setup-" & timeStamp() & ".txt"
	-- setup.pl rewrites the report itself; anything else it prints goes to a side file.
	set errorPath to reportPath & ".err"
	ca's NSFileManager's defaultManager()'s createFileAtPath:errorPath |contents|:(missing value) attributes:(missing value)
	set output to ca's NSFileHandle's fileHandleForWritingAtPath:errorPath
	set scanTask to ca's NSTask's alloc()'s init()
	scanTask's setLaunchPath:"/usr/bin/perl"
	scanTask's setArguments:{POSIX path of (path to resource "setup.pl"), reportPath, homeFolder()}
	scanTask's setStandardOutput:output
	scanTask's setStandardError:output
	scanTask's |launch|()
	keepAwake()
	output's closeFile()
	set {doneMessage, failMessage, stoppedMessage} to {"✅ Setup complete. You are ready to scan.", "❌ Setup did not finish. See the details below.", "Setup stopped. Choose ScallopAV > Set Up ClamAV… to continue later."}
	set runningTool to true
	beginActivity("Setting up ClamAV…", "ClamAV and virus definitions")
	currentLabel's setStringValue:""
	showElapsed()
end startSetup

-- Window ------------------------------------------------------------------

on buildWindow()
	set ca to current application
	set theWindow to ca's NSWindow's alloc()'s initWithContentRect:(ca's NSMakeRect(0, 0, 680, 540)) styleMask:15 backing:2 defer:false
	theWindow's setTitle:"ScallopAV"
	theWindow's setReleasedWhenClosed:false
	theWindow's setContentMinSize:(ca's NSMakeSize(680, 440))
	theWindow's |center|()
	set content to theWindow's contentView()
	
	-- Added first so that it sits behind every control. The PNG is already faded by make_artwork.swift.
	set artwork to ca's NSImage's alloc()'s initWithContentsOfFile:(POSIX path of (path to resource "Artwork.png"))
	set artView to ca's NSImageView's alloc()'s initWithFrame:(ca's NSMakeRect(20, 68, 640, 222))
	artView's setImage:artwork
	artView's setImageScaling:3 -- fit, keeping proportions
	artView's setAutoresizingMask:18
	content's addSubview:artView
	
	set macButton to makeButton("Scan My Mac", "scanMac:", 20, 488, 130)
	set folderButton to makeButton("Scan Folder…", "scanFolder:", 155, 488, 130)
	set fileButton to makeButton("Scan File…", "scanFile:", 290, 488, 130)
	set freshButton to makeButton("FreshClam", "runFreshclam:", 425, 488, 120)
	set includeBox to ca's NSButton's checkboxWithTitle:"Include media libraries (Photos, iPhoto, Music, iTunes, TV)" target:(missing value) action:(missing value)
	includeBox's setFrame:(ca's NSMakeRect(20, 464, 640, 18))
	includeBox's setAutoresizingMask:8
	content's addSubview:includeBox
	set prefs to ca's NSUserDefaults's standardUserDefaults()
	set autoBox to ca's NSButton's checkboxWithTitle:"Run FreshClam before each scan" target:me action:"saveSettings:"
	autoBox's setFrame:(ca's NSMakeRect(20, 438, 240, 18))
	autoBox's setAutoresizingMask:8
	autoBox's setState:((prefs's boolForKey:"autoUpdate") as boolean as integer)
	content's addSubview:autoBox
	set definitionsLabel to makeLabel("", 275, 435, 385)
	definitionsLabel's setAutoresizingMask:10
	definitionsLabel's setFont:(ca's NSFont's systemFontOfSize:12)
	set scanButtons to {macButton, folderButton, fileButton, freshButton, includeBox, autoBox}
	set stopButton to makeButton("Stop", "stopScan:", 565, 488, 95)
	stopButton's setAutoresizingMask:9
	stopButton's setEnabled:false
	
	set statusLabel to makeLabel("Ready. Choose what to scan.", 20, 402, 600)
	statusLabel's setFont:(ca's NSFont's boldSystemFontOfSize:15)
	set spinner to ca's NSProgressIndicator's alloc()'s initWithFrame:(ca's NSMakeRect(20, 385, 640, 14))
	spinner's setIndeterminate:true
	spinner's setDisplayedWhenStopped:false
	spinner's setAutoresizingMask:10
	content's addSubview:spinner
	
	set targetLabel to makeLabel("Target: —", 20, 355, 640)
	set countsLabel to makeLabel("Files scanned: 0    Infected: 0    Skipped: 0    Errors: 0    Elapsed: 00:00:00", 20, 332, 640)
	countsLabel's setFont:(ca's NSFont's monospacedDigitSystemFontOfSize:13 weight:0)
	set currentLabel to makeLabel("Last scanned: —", 20, 309, 640)
	currentLabel's setTextColor:(ca's NSColor's secondaryLabelColor())
	
	set scroller to ca's NSTextView's scrollableTextView()
	scroller's setFrame:(ca's NSMakeRect(20, 60, 640, 238))
	scroller's setAutoresizingMask:18
	scroller's setBorderType:2
	scroller's setDrawsBackground:false
	set resultsView to scroller's documentView()
	resultsView's setDrawsBackground:false
	resultsView's setEditable:false
	resultsView's setFont:(ca's NSFont's userFixedPitchFontOfSize:11)
	content's addSubview:scroller
	
	set reportButton to makeButton("Show Report", "showReport:", 20, 15, 115)
	reportButton's setAutoresizingMask:36
	reportButton's setEnabled:false
	set copyButton to makeButton("Copy Results", "copyResults:", 140, 15, 120)
	copyButton's setAutoresizingMask:36
	copyButton's setEnabled:false
	set quarantineButton to makeButton("Quarantine…", "quarantineThreats:", 440, 15, 112)
	quarantineButton's setAutoresizingMask:33
	set deleteButton to makeButton("Delete…", "deleteThreats:", 557, 15, 103)
	deleteButton's setAutoresizingMask:33
	set restoreButton to makeButton("Quarantined Files…", "restoreFiles:", 265, 15, 170)
	restoreButton's setAutoresizingMask:36
	enableThreatButtons()
	enableRestoreButton()
	showDefinitionsAge()
end buildWindow

on makeButton(theTitle, theAction, x, y, w)
	set ca to current application
	set b to ca's NSButton's buttonWithTitle:theTitle target:me action:theAction
	b's setFrame:(ca's NSMakeRect(x, y, w, 32))
	b's setAutoresizingMask:8
	theWindow's contentView()'s addSubview:b
	return b
end makeButton

on makeLabel(theText, x, y, w)
	set ca to current application
	set l to ca's NSTextField's labelWithString:theText
	l's setFrame:(ca's NSMakeRect(x, y, w, 20))
	l's setAutoresizingMask:10
	l's cell()'s setLineBreakMode:5 -- truncate in the middle
	theWindow's contentView()'s addSubview:l
	return l
end makeLabel

on showWindow()
	theWindow's makeKeyAndOrderFront:me
	current application's NSApp's activateIgnoringOtherApps:true
end showWindow

-- Actions -----------------------------------------------------------------

on scanMac:sender
	-- /System/Volumes mirrors the data already reachable from /, and /Volumes holds external and network disks.
	set excludes to {"--exclude-dir=^/dev", "--exclude-dir=^/System/Volumes", "--exclude-dir=^/Volumes", "--exclude-dir=^/private/var/vm"}
	requestScan("/", "My Mac (startup disk)", excludes)
end scanMac:

on scanFolder:sender
	try
		set chosen to POSIX path of (choose folder with prompt "Choose a folder to scan:")
	on error number -128
		return
	end try
	requestScan(chosen, chosen, {})
end scanFolder:

on scanFile:sender
	try
		set chosen to POSIX path of (choose file with prompt "Choose a file to scan:")
	on error number -128
		return
	end try
	requestScan(chosen, chosen, {})
end scanFile:

on stopScan:sender
	if isScanning() then
		set stopRequested to true
		statusLabel's setStringValue:"Stopping…"
		scanTask's terminate()
	end if
end stopScan:

on showReport:sender
	set u to current application's NSURL's fileURLWithPath:reportPath
	current application's NSWorkspace's sharedWorkspace()'s activateFileViewerSelectingURLs:{u}
end showReport:

on copyResults:sender
	set board to current application's NSPasteboard's generalPasteboard()
	board's clearContents()
	board's setString:(resultsView's |string|()) forType:(current application's NSPasteboardTypeString)
	copyButton's setTitle:"Copied ✓"
	my performSelector:"resetCopyTitle:" withObject:(missing value) afterDelay:1.5
end copyResults:

on resetCopyTitle:sender
	if copyButton is not missing value then copyButton's setTitle:"Copy Results"
end resetCopyTitle:

-- Scanning ----------------------------------------------------------------

-- The scanner chosen by refreshInstall, or missing value.
on findClamscan()
	if clamPath is "" then refreshInstall()
	if clamPath is not "" then return clamPath
	return missing value
end findClamscan

on isScanning()
	if scanTask is missing value then return false
	return (scanTask's isRunning()) as boolean
end isScanning

on startScan(targetPath, displayName, extraArgs)
	set ca to current application
	if isScanning() then return
	set clam to findClamscan()
	if clam is missing value then return

	set stamp to timeStamp()
	set reportPath to logFolder() & "/scan-" & stamp & ".txt"
	set statusPath to (ca's NSTemporaryDirectory() as text) & "clamscan-gui-" & stamp & ".status"
	
	set helper to POSIX path of (path to resource "scan_helper.pl")
	set includeMedia to ((includeBox's state()) as integer) as text
	set taskArgs to {helper, statusPath, reportPath, includeMedia, clam, "--database=" & definitionsPath, "--recursive", "--stdout", "--alert-exceeds-max"} & extraArgs & {"--", targetPath}
	
	set scanTask to ca's NSTask's alloc()'s init()
	scanTask's setLaunchPath:"/usr/bin/perl"
	scanTask's setArguments:taskArgs
	scanTask's |launch|()
	keepAwake()
	
	set runningTool to false
	set infectedPaths to {}
	beginActivity("Loading virus definitions…", displayName)
	currentLabel's setStringValue:"Last scanned: —"
	showCounts("0", "0", "0", "0")
end startScan

on beginActivity(message, displayName)
	set ca to current application
	set startDate to ca's NSDate's |date|()
	set shownReport to ""
	-- Callers that want text above the output set toolIntro after this.
	set toolIntro to ""
	set stopRequested to false
	resultsView's setString:""
	statusLabel's setStringValue:message
	targetLabel's setStringValue:("Target: " & displayName)
	repeat with b in scanButtons
		(contents of b)'s setEnabled:false
	end repeat
	stopButton's setEnabled:true
	reportButton's setEnabled:true
	copyButton's setEnabled:true
	quarantineButton's setEnabled:false
	deleteButton's setEnabled:false
	restoreButton's setEnabled:false
	spinner's startAnimation:me
	set pollTimer to ca's NSTimer's scheduledTimerWithTimeInterval:1.0 target:me selector:"poll:" userInfo:(missing value) repeats:true
end beginActivity

on endActivity(message)
	pollTimer's invalidate()
	set pollTimer to missing value
	spinner's stopAnimation:me
	repeat with b in scanButtons
		(contents of b)'s setEnabled:true
	end repeat
	stopButton's setEnabled:false
	statusLabel's setStringValue:message
	enableThreatButtons()
	enableRestoreButton()
	-- Setup or an update may have changed what is installed.
	refreshInstall()
	showDefinitionsAge()
	current application's NSApp's requestUserAttention:10
end endActivity

on logFolder()
	set logDir to POSIX path of (path to home folder) & "Library/Logs/ScallopAV"
	current application's NSFileManager's defaultManager()'s createDirectoryAtPath:logDir withIntermediateDirectories:true attributes:(missing value) |error|:(missing value)
	return logDir
end logFolder

on timeStamp()
	set fmt to current application's NSDateFormatter's alloc()'s init()
	fmt's setDateFormat:"yyyyMMdd-HHmmss"
	return (fmt's stringFromDate:(current application's NSDate's |date|())) as text
end timeStamp

-- Definition updates --------------------------------------------------------

on runFreshclam:sender
	if isScanning() then return
	set pendingScan to {}
	set updateNote to ""
	runUpdate()
end runFreshclam:

on runUpdate()
	refreshInstall()
	if findClamscan() is missing value then
		offerSetup(pendingScan)
		return
	end if
	if freshPath is "" then
		set pendingScan to {}
		checkSetup(false)
		activate
		display alert "FreshClam was not found" message "The ClamAV updater is missing. The steps to fix it are shown in the ScallopAV window." as critical
		return
	end if
	set infectedPaths to {}
	set {doneMessage, failMessage, stoppedMessage} to {"✅ FreshClam finished. See the details below.", "❌ FreshClam failed. See the details below.", "Update stopped."}
	-- ScallopAV's own settings and definitions folder: no system files and no administrator rights.
	runTool(freshPath, {"--stdout", "--config-file=" & configPath, "--datadir=" & definitionsPath}, "update", "Updating virus definitions…", "Virus definitions (freshclam, " & installSummary & ")")
end runUpdate

-- Scan requests, definitions age and sleep ----------------------------------

-- Updates first if asked to, otherwise warns when the definitions are old.
on requestScan(targetPath, displayName, extraArgs)
	if isScanning() then return
	set pendingScan to {}
	set updateNote to ""
	-- Picks up a ClamAV installed or removed while ScallopAV was open.
	refreshInstall()
	if findClamscan() is missing value then
		offerSetup({targetPath, displayName, extraArgs})
		return
	end if
	if (autoBox's state()) as integer is 1 then
		set pendingScan to {targetPath, displayName, extraArgs}
		runUpdate()
		return
	end if
	set {age, published} to definitionsAge()
	if age < 0 then
		-- No definitions yet: download them first, without asking.
		set pendingScan to {targetPath, displayName, extraArgs}
		runUpdate()
		return
	else if age > warningDays then
		set answer to display dialog "The virus definitions are " & age & my plural(age, " day") & " old (published " & published & "). Newer threats may be missed." buttons {"Cancel", "Scan Anyway", "Update First"} default button "Update First" cancel button "Cancel" with icon caution
		if button returned of answer is "Update First" then
			set pendingScan to {targetPath, displayName, extraArgs}
			runUpdate()
			return
		end if
	end if
	startScan(targetPath, displayName, extraArgs)
end requestScan

on plural(n, unit)
	if n is 1 then return unit
	return unit & "s"
end plural

-- Returns {age in days, publication date}, or {-1, ""} when there are no definitions.
on definitionsAge()
	set ca to current application
	set checker to POSIX path of (path to resource "definitions.pl")
	try
		set output to do shell script "/usr/bin/perl " & quoted form of checker & " " & quoted form of homeFolder()
	on error
		return {-1, ""}
	end try
	if output is "" then return {-1, ""}
	set publishedAt to (word 1 of output) as number
	set published to ca's NSDate's dateWithTimeIntervalSince1970:publishedAt
	set age to (-(published's timeIntervalSinceNow()) / 86400) div 1
	if age < 0 then set age to 0
	set shown to ca's NSDateFormatter's localizedStringFromDate:published dateStyle:2 timeStyle:0
	return {age as integer, shown as text}
end definitionsAge

on showDefinitionsAge()
	set ca to current application
	set {age, published} to definitionsAge()
	if installSummary is "" then
		set message to "⚠️ ClamAV not found"
		set colour to ca's NSColor's systemRedColor()
	else if age < 0 then
		set message to "⚠️ No virus definitions: click FreshClam"
		set colour to ca's NSColor's systemRedColor()
	else if age > warningDays then
		set message to "⚠️ Definitions are " & age & my plural(age, " day") & " old"
		set colour to ca's NSColor's systemRedColor()
	else
		set message to "ClamAV " & clamVersion & " · Definitions: " & published
		set colour to ca's NSColor's secondaryLabelColor()
	end if
	definitionsLabel's setStringValue:message
	definitionsLabel's setTextColor:colour
	if installSummary is "" then
		set tip to "ClamAV is not installed, or not where ScallopAV looks for it."
	else
		set tip to "Using " & installSummary & "."
	end if
	if age ≥ 0 then set tip to tip & return & "Definitions published " & published & ", " & age & my plural(age, " day") & " ago."
	definitionsLabel's setToolTip:tip
end showDefinitionsAge

on saveSettings:sender
	set prefs to current application's NSUserDefaults's standardUserDefaults()
	prefs's setBool:((autoBox's state()) as integer is 1) forKey:"autoUpdate"
end saveSettings:

-- Stops idle sleep until the current task ends; caffeinate exits with it.
on keepAwake()
	set helper to current application's NSTask's alloc()'s init()
	helper's setLaunchPath:"/usr/bin/caffeinate"
	helper's setArguments:{"-i", "-w", ((scanTask's processIdentifier()) as integer) as text}
	helper's |launch|()
end keepAwake

-- Restore -------------------------------------------------------------------

on quarantinedItems()
	set lister to POSIX path of (path to resource "restore.pl")
	set output to do shell script "/usr/bin/perl " & quoted form of lister & " list " & quoted form of quarantineFolder() without altering line endings
	set found to {}
	repeat with aLine in paragraphs of output
		if (contents of aLine) is not "" then set end of found to (contents of aLine)
	end repeat
	return found
end quarantinedItems

on enableRestoreButton()
	try
		restoreButton's setEnabled:((count of quarantinedItems()) > 0)
	on error
		restoreButton's setEnabled:false
	end try
end enableRestoreButton

on restoreFiles:sender
	if isScanning() then return
	set found to quarantinedItems()
	if found is {} then return
	set choices to {}
	set names to {}
	set oldDelimiters to AppleScript's text item delimiters
	set AppleScript's text item delimiters to tab
	repeat with i from 1 to count of found
		set {itemName, signature, stamp, original} to text items 1 thru 4 of (item i of found)
		set end of names to itemName
		set end of choices to (i as text) & ". " & original & "  —  " & signature
	end repeat
	set AppleScript's text item delimiters to oldDelimiters
	set picked to choose from list choices with title "Quarantined Files" with prompt "Select files, then choose whether to restore them or delete them permanently." OK button name "Next…" with multiple selections allowed
	if picked is false then return
	set chosenNames to {}
	repeat with choice in picked
		set dotAt to offset of "." in (contents of choice)
		set end of chosenNames to item ((text 1 thru (dotAt - 1) of (contents of choice)) as integer) of names
	end repeat
	set n to count of chosenNames
	try
		set answer to display dialog "What should happen to the " & n & " selected file(s)?" & return & return & "Delete Permanently removes them for good. This cannot be undone." & return & return & "Restore puts them back where they were. ClamAV flagged them as threats, so restore only files you are sure are safe." buttons {"Cancel", "Delete Permanently", "Restore"} default button "Cancel" cancel button "Cancel" with icon caution
	on error number -128
		return
	end try
	if button returned of answer is "Restore" then
		restoreNames(chosenNames, "restore")
	else
		restoreNames(chosenNames, "delete")
	end if
end restoreFiles:

-- action is "restore" or "delete".
on restoreNames(chosenNames, action)
	set restorer to POSIX path of (path to resource "restore.pl")
	set pendingScan to {}
	set updateNote to ""
	set infectedPaths to {}
	if action is "restore" then
		set {doneMessage, failMessage, title_} to {"✅ Files restored.", "⚠️ Some files were not restored. See the details below.", "Restoring…"}
	else
		set {doneMessage, failMessage, title_} to {"✅ Files deleted from quarantine.", "⚠️ Some files were not deleted. See the details below.", "Deleting from quarantine…"}
	end if
	set stoppedMessage to "Stopped. See the details below."
	runTool("/usr/bin/perl", {restorer, action, quarantineFolder()} & chosenNames, "quarantine-" & action, title_, ((count of chosenNames) as text) & " quarantined file(s)")
end restoreNames

-- Threats -------------------------------------------------------------------

on quarantineFolder()
	return POSIX path of (path to home folder) & "Library/Application Support/ScallopAV/Quarantine"
end quarantineFolder

on enableThreatButtons()
	set hasThreats to (count of infectedPaths) > 0
	quarantineButton's setEnabled:hasThreats
	deleteButton's setEnabled:hasThreats
end enableThreatButtons

on pickThreats(verb)
	set picked to choose from list infectedPaths with title (verb & " Threats") with prompt ("Select the files to " & verb & ". If a threat is inside an archive, the whole file is affected.") default items infectedPaths OK button name verb with multiple selections allowed
	if picked is false then return {}
	return picked
end pickThreats

on quarantineThreats:sender
	if isScanning() then return
	set picked to pickThreats("Quarantine")
	if picked is not {} then actOnThreats("quarantine", picked)
end quarantineThreats:

on deleteThreats:sender
	if isScanning() then return
	set picked to pickThreats("Delete")
	if picked is {} then return
	try
		display dialog "Permanently delete " & (count of picked) & " file(s)? This cannot be undone." buttons {"Cancel", "Delete Permanently"} default button "Cancel" cancel button "Cancel" with icon caution
	on error number -128
		return
	end try
	actOnThreats("delete", picked)
end deleteThreats:

on actOnThreats(mode, picked)
	set clam to findClamscan()
	if clam is missing value then return
	set pendingScan to {}
	set updateNote to ""
	set script_ to POSIX path of (path to resource "threat_action.pl")
	if mode is "quarantine" then
		set {title_, done_} to {"Quarantining…", "✅ Files moved to quarantine."}
	else
		set {title_, done_} to {"Deleting…", "✅ Files deleted."}
	end if
	set {doneMessage, failMessage, stoppedMessage} to {done_, "⚠️ Some files were not processed. See the details below.", "Stopped. See the details below."}
	runTool("/usr/bin/perl", {script_, mode, quarantineFolder(), clam, definitionsPath} & picked, mode, title_, ((count of picked) as text) & " selected file(s)")
end actOnThreats

-- Runs a command whose output is shown as it arrives.
on runTool(executable, toolArgs, logName, title_, displayName)
	set ca to current application
	set errorPath to ""
	set reportPath to logFolder() & "/" & logName & "-" & timeStamp() & ".txt"
	ca's NSFileManager's defaultManager()'s createFileAtPath:reportPath |contents|:(missing value) attributes:(missing value)
	set output to ca's NSFileHandle's fileHandleForWritingAtPath:reportPath
	
	set scanTask to ca's NSTask's alloc()'s init()
	scanTask's setLaunchPath:executable
	scanTask's setArguments:toolArgs
	scanTask's setStandardOutput:output
	scanTask's setStandardError:output
	scanTask's |launch|()
	keepAwake()
	output's closeFile()
	
	set runningTool to true
	beginActivity(title_, displayName)
	currentLabel's setStringValue:""
	showElapsed()
end runTool

on pollTool()
	set stillRunning to isScanning()
	showElapsed()
	showReportText()
	if stillRunning then return
	-- Files that were moved or deleted drop off the list.
	set remaining to {}
	repeat with p in infectedPaths
		if (current application's NSFileManager's defaultManager()'s fileExistsAtPath:(contents of p)) as boolean then set end of remaining to (contents of p)
	end repeat
	set infectedPaths to remaining
	-- Anything setup.pl printed outside its report, such as a Perl error, is added below it.
	if errorPath is not "" then
		set extra to readText(errorPath)
		current application's NSFileManager's defaultManager()'s removeItemAtPath:errorPath |error|:(missing value)
		set errorPath to ""
		if extra is not "" then resultsView's setString:(readText(reportPath) & linefeed & extra)
	end if
	set wasSetup to setupActive
	set setupActive to false
	if pendingScan is not {} and wasSetup and (stopRequested or (scanTask's terminationStatus()) as integer is not 0) then
		-- Setup did not finish, so the scan that was waiting for it is dropped.
		set pendingScan to {}
	end if
	if pendingScan is not {} then
		set {targetPath, displayName, extraArgs} to pendingScan
		set pendingScan to {}
		if stopRequested then
			endActivity("Update stopped. The scan was not started.")
		else
			if not wasSetup and (scanTask's terminationStatus()) as integer is not 0 then set updateNote to "WARNING: FreshClam failed, so this scan uses the existing definitions." & linefeed & "Details: " & reportPath & linefeed & linefeed
			endActivity("Starting the scan…")
			startScan(targetPath, displayName, extraArgs)
		end if
	else if stopRequested then
		endActivity(stoppedMessage)
	else if (scanTask's terminationStatus()) as integer is 0 then
		endActivity(doneMessage)
	else
		endActivity(failMessage)
	end if
end pollTool

on poll:sender
	if runningTool then
		pollTool()
		return
	end if
	set stillRunning to isScanning()
	set info to readText(statusPath)
	set state to valueFor("state", info)
	showCounts(valueFor("scanned", info), valueFor("infected", info), valueFor("errors", info), valueFor("skipped", info))
	set lastFile to valueFor("current", info)
	if lastFile is not "" then currentLabel's setStringValue:("Last scanned: " & lastFile)
	if stillRunning and state is "scanning" then statusLabel's setStringValue:"Scanning…"
	
	showReportText()
	
	if not stillRunning then finishScan(state, valueFor("infected", info), valueFor("skipped", info), valueFor("libskipped", info))
end poll:

on showReportText()
	set reportText to readText(reportPath)
	if updateNote is not "" and not runningTool then set reportText to updateNote & reportText
	if toolIntro is not "" and runningTool then set reportText to toolIntro & linefeed & "────────────────────────────────────────" & linefeed & linefeed & reportText
	if reportText is not shownReport then
		set shownReport to reportText
		resultsView's setString:reportText
		resultsView's scrollToEndOfDocument:me
	end if
end showReportText

on finishScan(state, infected, skipped, libSkipped)
	set listPath to statusPath & ".infected"
	set infectedPaths to {}
	repeat with aLine in paragraphs of readText(listPath)
		if (contents of aLine) is not "" then set end of infectedPaths to (contents of aLine)
	end repeat
	current application's NSFileManager's defaultManager()'s removeItemAtPath:listPath |error|:(missing value)
	if state is "refused" then
		set message to "Not scanned. See the details below."
	else if state is "clean" then
		set message to "✅ Scan complete. No threats found."
		if libSkipped is "1" then set message to "✅ No threats found. Media libraries were not scanned."
	else if state is "infected" then
		set message to "⚠️ Threats found: " & infected & ". Quarantine or delete them below."
	else if state is "partial" then
		set message to "⚠️ No threats found, but " & skipped & " file(s) were too large to scan fully."
	else if state is "incomplete" then
		set message to "Scan finished with errors. No threats found in the files that were read."
	else if state is "stopped" then
		set message to "Scan stopped. Results are partial."
		if infected is not "0" then set message to "⚠️ Scan stopped. Threats found so far: " & infected
	else
		set message to "❌ Scan failed. See the details below."
	end if
	set noticePath to statusPath & ".notice"
	set notice to readText(noticePath)
	if notice is not "" then
		if infectedPaths is {} then
			set message to "⚠️ Threats found: " & infected & ". Manual removal is needed: see below."
		else
			set message to "⚠️ Threats found: " & infected & ". Some need manual removal: see below."
		end if
	end if
	set fm to current application's NSFileManager's defaultManager()
	fm's removeItemAtPath:statusPath |error|:(missing value)
	fm's removeItemAtPath:noticePath |error|:(missing value)
	endActivity(message)
	if notice is not "" then
		activate
		display alert "Manual removal needed" message notice as critical
	end if
end finishScan

on elapsedTime()
	set secs to (-(startDate's timeIntervalSinceNow())) as integer
	return pad(secs div 3600) & ":" & pad(secs mod 3600 div 60) & ":" & pad(secs mod 60)
end elapsedTime

on showElapsed()
	countsLabel's setStringValue:("Elapsed: " & elapsedTime())
end showElapsed

on showCounts(scanned, infected, errorCount, skipped)
	set elapsed to elapsedTime()
	if scanned is "" then set {scanned, infected, errorCount, skipped} to {"0", "0", "0", "0"}
	countsLabel's setStringValue:("Files scanned: " & scanned & "    Infected: " & infected & "    Skipped: " & skipped & "    Errors: " & errorCount & "    Elapsed: " & elapsed)
end showCounts

on pad(n)
	return text -2 thru -1 of ("0" & n)
end pad

on readText(p)
	set s to current application's NSString's stringWithContentsOfFile:p encoding:4 |error|:(missing value)
	if s is missing value then return ""
	return s as text
end readText

on valueFor(key, info)
	repeat with aLine in paragraphs of info
		if aLine starts with (key & "=") then
			if (length of aLine) = (length of key) + 1 then return ""
			return text ((length of key) + 2) thru -1 of aLine
		end if
	end repeat
	return ""
end valueFor
