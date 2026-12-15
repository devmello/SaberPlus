///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

part of 'strings.g.dart';

// Path: <root>
typedef TranslationsEn = Translations; // ignore: unused_element
class Translations with BaseTranslations<AppLocale, Translations> {
	/// Returns the current translations of the given [context].
	///
	/// Usage:
	/// final t = Translations.of(context);
	static Translations of(BuildContext context) => InheritedLocaleData.of<AppLocale, Translations>(context).translations;

	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	Translations({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.en,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  );

	/// Metadata for the translations of <en>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	late final Translations _root = this; // ignore: unused_field

	Translations $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => Translations(meta: meta ?? this.$meta);

	// Translations
	late final Translations$common$en common = Translations$common$en.internal(_root);
	late final Translations$home$en home = Translations$home$en.internal(_root);
	late final Translations$sentry$en sentry = Translations$sentry$en.internal(_root);
	late final Translations$settings$en settings = Translations$settings$en.internal(_root);
	late final Translations$logs$en logs = Translations$logs$en.internal(_root);
	late final Translations$login$en login = Translations$login$en.internal(_root);
	late final Translations$profile$en profile = Translations$profile$en.internal(_root);
	late final Translations$appInfo$en appInfo = Translations$appInfo$en.internal(_root);
	late final Translations$update$en update = Translations$update$en.internal(_root);
	late final Translations$editor$en editor = Translations$editor$en.internal(_root);
	late final Translations$handwriting$en handwriting = Translations$handwriting$en.internal(_root);
	late final Translations$math$en math = Translations$math$en.internal(_root);
	late final Translations$tables$en tables = Translations$tables$en.internal(_root);
	late final Translations$ai$en ai = Translations$ai$en.internal(_root);
	late final Translations$tags$en tags = Translations$tags$en.internal(_root);
	late final Translations$noteLinks$en noteLinks = Translations$noteLinks$en.internal(_root);
	late final Translations$scan$en scan = Translations$scan$en.internal(_root);
	late final Translations$quickNote$en quickNote = Translations$quickNote$en.internal(_root);
	late final Translations$search$en search = Translations$search$en.internal(_root);
	late final Translations$audio$en audio = Translations$audio$en.internal(_root);
	late final Translations$peerSync$en peerSync = Translations$peerSync$en.internal(_root);
}

// Path: common
class Translations$common$en {
	Translations$common$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Done'
	String get done => 'Done';

	/// en: 'Continue'
	String get continueBtn => 'Continue';

	/// en: 'Cancel'
	String get cancel => 'Cancel';
}

// Path: home
class Translations$home$en {
	Translations$home$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$home$tabs$en tabs = Translations$home$tabs$en.internal(_root);
	late final Translations$home$titles$en titles = Translations$home$titles$en.internal(_root);
	late final Translations$home$tooltips$en tooltips = Translations$home$tooltips$en.internal(_root);
	late final Translations$home$create$en create = Translations$home$create$en.internal(_root);

	/// en: 'Welcome to SaberPlus'
	String get welcome => 'Welcome to SaberPlus';

	/// en: 'The file you selected is not supported. Please select an sbn, sbn2, sba, or pdf file.'
	String get invalidFormat => 'The file you selected is not supported. Please select an sbn, sbn2, sba, or pdf file.';

	/// en: 'No files found'
	String get noFiles => 'No files found';

	/// en: 'No preview available'
	String get noPreviewAvailable => 'No preview available';

	/// en: 'Tap the + button to create a new note'
	String get createNewNote => 'Tap the + button to create a new note';

	/// en: 'Go back to the previous folder'
	String get backFolder => 'Go back to the previous folder';

	late final Translations$home$newFolder$en newFolder = Translations$home$newFolder$en.internal(_root);
	late final Translations$home$renameNote$en renameNote = Translations$home$renameNote$en.internal(_root);
	late final Translations$home$moveNote$en moveNote = Translations$home$moveNote$en.internal(_root);

	/// en: 'Delete note'
	String get deleteNote => 'Delete note';

	late final Translations$home$deleteNoteDialog$en deleteNoteDialog = Translations$home$deleteNoteDialog$en.internal(_root);
	late final Translations$home$renameFolder$en renameFolder = Translations$home$renameFolder$en.internal(_root);
	late final Translations$home$deleteFolder$en deleteFolder = Translations$home$deleteFolder$en.internal(_root);
	late final Translations$home$sort$en sort = Translations$home$sort$en.internal(_root);
	late final Translations$home$layout$en layout = Translations$home$layout$en.internal(_root);
}

// Path: sentry
class Translations$sentry$en {
	Translations$sentry$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$sentry$consent$en consent = Translations$sentry$consent$en.internal(_root);
}

// Path: settings
class Translations$settings$en {
	Translations$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$settings$prefCategories$en prefCategories = Translations$settings$prefCategories$en.internal(_root);
	late final Translations$settings$prefLabels$en prefLabels = Translations$settings$prefLabels$en.internal(_root);
	late final Translations$settings$prefDescriptions$en prefDescriptions = Translations$settings$prefDescriptions$en.internal(_root);
	late final Translations$settings$themeModes$en themeModes = Translations$settings$themeModes$en.internal(_root);
	late final Translations$settings$layoutSizes$en layoutSizes = Translations$settings$layoutSizes$en.internal(_root);
	late final Translations$settings$accentColorPicker$en accentColorPicker = Translations$settings$accentColorPicker$en.internal(_root);

	/// en: 'Auto'
	String get systemLanguage => 'Auto';

	List<String> get axisDirections => [
		'Top',
		'Right',
		'Bottom',
		'Left',
	];
	late final Translations$settings$reset$en reset = Translations$settings$reset$en.internal(_root);

	/// en: 'Resync everything'
	String get resyncEverything => 'Resync everything';

	/// en: 'Open SaberPlus folder'
	String get openDataDir => 'Open SaberPlus folder';

	late final Translations$settings$customDataDir$en customDataDir = Translations$settings$customDataDir$en.internal(_root);

	/// en: 'Never'
	String get autosaveDisabled => 'Never';

	/// en: 'Never'
	String get shapeRecognitionDisabled => 'Never';
}

// Path: logs
class Translations$logs$en {
	Translations$logs$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Logs'
	String get logs => 'Logs';

	/// en: 'View logs'
	String get viewLogs => 'View logs';

	/// en: 'Logs contain information useful for debugging and development'
	String get debuggingInfo => 'Logs contain information useful for debugging and development';

	/// en: 'No logs here!'
	String get noLogs => 'No logs here!';

	/// en: 'Logs will appear here as you use the app'
	String get useTheApp => 'Logs will appear here as you use the app';
}

// Path: login
class Translations$login$en {
	Translations$login$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Login'
	String get title => 'Login';

	late final Translations$login$form$en form = Translations$login$form$en.internal(_root);

	/// en: 'Don't have an account yet? ${linkToSignup(Sign up now)}!'
	TextSpan signup({required InlineSpanBuilder linkToSignup}) => TextSpan(children: [
		const TextSpan(text: 'Don\'t have an account yet? '),
		linkToSignup('Sign up now'),
		const TextSpan(text: '!'),
	]);

	/// en: 'Not you? ${undoLogin(Choose another account)}.'
	TextSpan notYou({required InlineSpanBuilder undoLogin}) => TextSpan(children: [
		const TextSpan(text: 'Not you? '),
		undoLogin('Choose another account'),
		const TextSpan(text: '.'),
	]);

	late final Translations$login$status$en status = Translations$login$status$en.internal(_root);
	late final Translations$login$ncLoginStep$en ncLoginStep = Translations$login$ncLoginStep$en.internal(_root);
	late final Translations$login$encLoginStep$en encLoginStep = Translations$login$encLoginStep$en.internal(_root);
}

// Path: profile
class Translations$profile$en {
	Translations$profile$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'My profile'
	String get title => 'My profile';

	/// en: 'Log out'
	String get logout => 'Log out';

	/// en: 'You're using $used of $total ($percent%)'
	String quotaUsage({required Object used, required Object total, required Object percent}) => 'You\'re using ${used} of ${total} (${percent}%)';

	/// en: 'You're using $used'
	String quotaUsageUncapped({required Object used}) => 'You\'re using ${used}';

	/// en: 'Connected to'
	String get connectedTo => 'Connected to';

	late final Translations$profile$quickLinks$en quickLinks = Translations$profile$quickLinks$en.internal(_root);

	/// en: 'Frequently asked questions'
	String get faqTitle => 'Frequently asked questions';

	List<dynamic> get faq => [
		Translations$profile$faq$0$en.internal(_root),
		Translations$profile$faq$1$en.internal(_root),
		Translations$profile$faq$2$en.internal(_root),
		Translations$profile$faq$3$en.internal(_root),
	];
}

// Path: appInfo
class Translations$appInfo$en {
	Translations$appInfo$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'SaberPlus, a modified version of Saber Saber Copyright © 2022-$buildYear Adil Hanney This program comes with absolutely no warranty. This is free software, and you are welcome to redistribute it under certain conditions.'
	String licenseNotice({required Object buildYear}) => 'SaberPlus, a modified version of Saber\nSaber  Copyright © 2022-${buildYear}  Adil Hanney\nThis program comes with absolutely no warranty. This is free software, and you are welcome to redistribute it under certain conditions.';

	/// en: 'DEBUG'
	String get debug => 'DEBUG';

	/// en: 'Tap here to sponsor me or buy more storage'
	String get sponsorButton => 'Tap here to sponsor me or buy more storage';

	/// en: 'Tap here to view more license information'
	String get licenseButton => 'Tap here to view more license information';

	/// en: 'Tap here to view the privacy policy'
	String get privacyPolicyButton => 'Tap here to view the privacy policy';
}

// Path: update
class Translations$update$en {
	Translations$update$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Update available'
	String get updateAvailable => 'Update available';

	/// en: 'A new version of the app is available:'
	String get updateAvailableDescription => 'A new version of the app is available:';

	/// en: 'Update'
	String get update => 'Update';

	/// en: 'The download isn't available yet for your platform. Please check back shortly.'
	String get downloadNotAvailableYet => 'The download isn\'t available yet for your platform. Please check back shortly.';
}

// Path: editor
class Translations$editor$en {
	Translations$editor$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$editor$toolbar$en toolbar = Translations$editor$toolbar$en.internal(_root);
	late final Translations$editor$pens$en pens = Translations$editor$pens$en.internal(_root);
	late final Translations$editor$penOptions$en penOptions = Translations$editor$penOptions$en.internal(_root);
	late final Translations$editor$colors$en colors = Translations$editor$colors$en.internal(_root);
	late final Translations$editor$imageOptions$en imageOptions = Translations$editor$imageOptions$en.internal(_root);
	late final Translations$editor$selectionBar$en selectionBar = Translations$editor$selectionBar$en.internal(_root);
	late final Translations$editor$menu$en menu = Translations$editor$menu$en.internal(_root);
	late final Translations$editor$photoPdfError$en photoPdfError = Translations$editor$photoPdfError$en.internal(_root);
	late final Translations$editor$readOnlyBanner$en readOnlyBanner = Translations$editor$readOnlyBanner$en.internal(_root);
	late final Translations$editor$versionTooNew$en versionTooNew = Translations$editor$versionTooNew$en.internal(_root);
	late final Translations$editor$quill$en quill = Translations$editor$quill$en.internal(_root);
	late final Translations$editor$hud$en hud = Translations$editor$hud$en.internal(_root);

	/// en: 'Pages'
	String get pages => 'Pages';

	/// en: 'Untitled'
	String get untitled => 'Untitled';

	/// en: 'Saving your changes… You can safely exit the editor when it's done'
	String get needsToSaveBeforeExiting => 'Saving your changes… You can safely exit the editor when it\'s done';
}

// Path: handwriting
class Translations$handwriting$en {
	Translations$handwriting$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Convert to text'
	String get convertToText => 'Convert to text';

	late final Translations$handwriting$settings$en settings = Translations$handwriting$settings$en.internal(_root);

	/// en: 'No handwriting in the selection'
	String get noHandwriting => 'No handwriting in the selection';

	/// en: 'Handwriting recognition isn't available on this device'
	String get unsupported => 'Handwriting recognition isn\'t available on this device';

	/// en: 'This language isn't supported for handwriting recognition'
	String get invalidLanguage => 'This language isn\'t supported for handwriting recognition';

	late final Translations$handwriting$download$en download = Translations$handwriting$download$en.internal(_root);

	/// en: 'Recognizing handwriting…'
	String get recognizing => 'Recognizing handwriting…';

	/// en: 'Couldn't recognize the handwriting'
	String get recognitionFailed => 'Couldn\'t recognize the handwriting';

	/// en: 'No text was recognized'
	String get nothingRecognized => 'No text was recognized';

	late final Translations$handwriting$result$en result = Translations$handwriting$result$en.internal(_root);

	/// en: 'Retry'
	String get retry => 'Retry';
}

// Path: math
class Translations$math$en {
	Translations$math$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Convert math'
	String get convert => 'Convert math';

	/// en: 'Recognizing math…'
	String get recognizing => 'Recognizing math…';

	late final Translations$math$editor$en editor = Translations$math$editor$en.internal(_root);
	late final Translations$math$actions$en actions = Translations$math$actions$en.internal(_root);
	late final Translations$math$solver$en solver = Translations$math$solver$en.internal(_root);
	late final Translations$math$errors$en errors = Translations$math$errors$en.internal(_root);
	late final Translations$math$imageOptions$en imageOptions = Translations$math$imageOptions$en.internal(_root);
	late final Translations$math$pdf$en pdf = Translations$math$pdf$en.internal(_root);
	late final Translations$math$graph$en graph = Translations$math$graph$en.internal(_root);
	late final Translations$math$settings$en settings = Translations$math$settings$en.internal(_root);
}

// Path: tables
class Translations$tables$en {
	Translations$tables$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Table'
	String get button => 'Table';

	/// en: 'Edit table'
	String get edit => 'Edit table';

	/// en: 'Header row'
	String get headerRow => 'Header row';

	/// en: 'Couldn't draw the table.'
	String get render => 'Couldn\'t draw the table.';

	late final Translations$tables$size$en size = Translations$tables$size$en.internal(_root);
	late final Translations$tables$editor$en editor = Translations$tables$editor$en.internal(_root);
}

// Path: ai
class Translations$ai$en {
	Translations$ai$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Writing tools'
	String get tools => 'Writing tools';

	/// en: 'Writing tools for the selection'
	String get selectionTools => 'Writing tools for the selection';

	/// en: 'Summarize'
	String get summarize => 'Summarize';

	/// en: 'Format text'
	String get format => 'Format text';

	/// en: 'Translate'
	String get translate => 'Translate';

	/// en: 'Check spelling'
	String get spellCheck => 'Check spelling';

	late final Translations$ai$working$en working = Translations$ai$working$en.internal(_root);
	late final Translations$ai$result$en result = Translations$ai$result$en.internal(_root);
	late final Translations$ai$empty$en empty = Translations$ai$empty$en.internal(_root);

	/// en: 'This text is too long to format at once. Select part of it and try again.'
	String get formatTooLong => 'This text is too long to format at once. Select part of it and try again.';

	late final Translations$ai$translateDialog$en translateDialog = Translations$ai$translateDialog$en.internal(_root);
	late final Translations$ai$spelling$en spelling = Translations$ai$spelling$en.internal(_root);
	late final Translations$ai$setup$en setup = Translations$ai$setup$en.internal(_root);
	late final Translations$ai$errors$en errors = Translations$ai$errors$en.internal(_root);
	late final Translations$ai$settings$en settings = Translations$ai$settings$en.internal(_root);
}

// Path: tags
class Translations$tags$en {
	Translations$tags$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Tags'
	String get title => 'Tags';

	/// en: 'Add tag'
	String get add => 'Add tag';

	/// en: 'Add a tag'
	String get addTitle => 'Add a tag';

	/// en: 'Tag name'
	String get hint => 'Tag name';

	/// en: 'Your tags'
	String get existing => 'Your tags';

	/// en: 'Remove tag'
	String get remove => 'Remove tag';

	/// en: '+$n'
	String more({required Object n}) => '+${n}';

	/// en: 'Show notes tagged $tag'
	String filter({required Object tag}) => 'Show notes tagged ${tag}';
}

// Path: noteLinks
class Translations$noteLinks$en {
	Translations$noteLinks$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Link to a note'
	String get insert => 'Link to a note';

	/// en: 'Link to a note'
	String get pickTitle => 'Link to a note';

	/// en: 'Search notes'
	String get search => 'Search notes';

	/// en: 'You don't have any other notes yet'
	String get noNotes => 'You don\'t have any other notes yet';

	/// en: 'No notes match your search'
	String get noMatches => 'No notes match your search';

	/// en: 'Copy link to this note'
	String get copy => 'Copy link to this note';

	/// en: 'Link copied. Paste it into typed text to link to this note.'
	String get copied => 'Link copied. Paste it into typed text to link to this note.';

	/// en: 'Couldn't find "$name". It may have been renamed, moved or deleted.'
	String missing({required Object name}) => 'Couldn\'t find "${name}". It may have been renamed, moved or deleted.';
}

// Path: scan
class Translations$scan$en {
	Translations$scan$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Scan'
	String get scan => 'Scan';

	/// en: 'Copy text'
	String get copyText => 'Copy text';

	/// en: 'Insert as text'
	String get insertText => 'Insert as text';

	/// en: 'Finding text…'
	String get recognizing => 'Finding text…';

	/// en: 'Text copied'
	String get textCopied => 'Text copied';

	/// en: 'No text found in this image'
	String get noText => 'No text found in this image';

	/// en: 'Couldn't find the text in this image'
	String get recognitionFailed => 'Couldn\'t find the text in this image';

	/// en: 'The scanner isn't available on this device. It needs Google Play services, and an internet connection the first time.'
	String get unavailable => 'The scanner isn\'t available on this device. It needs Google Play services, and an internet connection the first time.';

	/// en: 'Couldn't scan the pages'
	String get failed => 'Couldn\'t scan the pages';

	/// en: '(one) {Added the scanned page at the end of the note} (other) {Added $n scanned pages at the end of the note}'
	String addedPages({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Added the scanned page at the end of the note',
		other: 'Added ${n} scanned pages at the end of the note',
	);
}

// Path: quickNote
class Translations$quickNote$en {
	Translations$quickNote$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$quickNote$settings$en settings = Translations$quickNote$settings$en.internal(_root);
}

// Path: search
class Translations$search$en {
	Translations$search$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Search notes'
	String get tooltip => 'Search notes';

	/// en: 'Search notes'
	String get hint => 'Search notes';

	/// en: 'Find notes by their title, typed text, equations, graphs and handwriting.'
	String get prompt => 'Find notes by their title, typed text, equations, graphs and handwriting.';

	/// en: 'Find notes by their title, typed text, equations and graphs. Handwriting can't be searched on this device.'
	String get promptWithoutHandwriting => 'Find notes by their title, typed text, equations and graphs. Handwriting can\'t be searched on this device.';

	/// en: 'No notes found'
	String get noResults => 'No notes found';

	/// en: 'Indexing notes… $n left'
	String indexing({required Object n}) => 'Indexing notes… ${n} left';

	/// en: 'Handwriting isn't searchable yet. Download the handwriting recognition model in Settings.'
	String get handwritingModelMissing => 'Handwriting isn\'t searchable yet. Download the handwriting recognition model in Settings.';

	/// en: 'Open settings'
	String get openSettings => 'Open settings';

	/// en: 'Page $n'
	String page({required Object n}) => 'Page ${n}';

	late final Translations$search$matched$en matched = Translations$search$matched$en.internal(_root);
}

// Path: audio
class Translations$audio$en {
	Translations$audio$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Audio recordings'
	String get title => 'Audio recordings';

	/// en: 'Record audio'
	String get record => 'Record audio';

	/// en: 'Stop recording'
	String get stopRecording => 'Stop recording';

	/// en: 'Recording $time'
	String recordingFor({required Object time}) => 'Recording ${time}';

	/// en: 'Recordings'
	String get recordings => 'Recordings';

	/// en: 'No recordings yet'
	String get noRecordings => 'No recordings yet';

	/// en: 'Play'
	String get play => 'Play';

	/// en: 'Pause'
	String get pause => 'Pause';

	/// en: 'Close'
	String get close => 'Close';

	/// en: 'Play from here'
	String get playFromHere => 'Play from here';

	/// en: 'Delete recording'
	String get delete => 'Delete recording';

	/// en: 'Delete this recording?'
	String get deleteTitle => 'Delete this recording?';

	/// en: 'The audio and its transcript will be removed from this note. This can't be undone.'
	String get deleteMessage => 'The audio and its transcript will be removed from this note. This can\'t be undone.';

	/// en: 'SaberPlus needs access to the microphone to record.'
	String get microphoneDenied => 'SaberPlus needs access to the microphone to record.';

	/// en: 'Couldn't start recording.'
	String get recordingFailed => 'Couldn\'t start recording.';

	/// en: 'Recording stopped because the microphone was interrupted. What was recorded is saved.'
	String get recordingStopped => 'Recording stopped because the microphone was interrupted. What was recorded is saved.';

	/// en: 'Couldn't play this recording.'
	String get playbackFailed => 'Couldn\'t play this recording.';

	late final Translations$audio$transcript$en transcript = Translations$audio$transcript$en.internal(_root);
	late final Translations$audio$settings$en settings = Translations$audio$settings$en.internal(_root);
}

// Path: peerSync
class Translations$peerSync$en {
	Translations$peerSync$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'SaberPlus Sync'
	String get title => 'SaberPlus Sync';

	/// en: 'Sync with a SaberPlus server'
	String get connect => 'Sync with a SaberPlus server';

	/// en: 'Your notes sync with SaberPlus Sync on a home server like an Umbrel, or with SaberPlus on your computer, while SaberPlus is open here. No Nextcloud needed.'
	String get connectDescription => 'Your notes sync with SaberPlus Sync on a home server like an Umbrel, or with SaberPlus on your computer, while SaberPlus is open here. No Nextcloud needed.';

	/// en: 'Scan QR code'
	String get scan => 'Scan QR code';

	/// en: 'Fills in the address and code from the server's page'
	String get scanDescription => 'Fills in the address and code from the server\'s page';

	/// en: 'Point the camera at the QR code on your SaberPlus Sync server's page'
	String get scanHint => 'Point the camera at the QR code on your SaberPlus Sync server\'s page';

	/// en: 'That's not a SaberPlus pairing code. Look for the one on your SaberPlus Sync server's page.'
	String get notPairing => 'That\'s not a SaberPlus pairing code. Look for the one on your SaberPlus Sync server\'s page.';

	/// en: 'Couldn't use the camera: $message'
	String cameraFailed({required Object message}) => 'Couldn\'t use the camera: ${message}';

	/// en: 'Server's address'
	String get address => 'Server\'s address';

	/// en: 'Its Tailscale name or IP address, and port, as shown on the server's page or in SaberPlus's settings on the computer'
	String get addressDescription => 'Its Tailscale name or IP address, and port, as shown on the server\'s page or in SaberPlus\'s settings on the computer';

	/// en: 'Pairing code'
	String get code => 'Pairing code';

	/// en: 'Shown on the server's page or in SaberPlus's settings on the computer'
	String get codeDescription => 'Shown on the server\'s page or in SaberPlus\'s settings on the computer';

	/// en: 'Let your other devices sync with this computer'
	String get serve => 'Let your other devices sync with this computer';

	/// en: 'Your notes sync directly with SaberPlus on your other devices over Tailscale, while SaberPlus is open here. No server needed.'
	String get serveDescription => 'Your notes sync directly with SaberPlus on your other devices over Tailscale, while SaberPlus is open here. No server needed.';

	/// en: 'New pairing code'
	String get newCode => 'New pairing code';

	/// en: 'Your other devices need the new code to sync again'
	String get newCodeDescription => 'Your other devices need the new code to sync again';

	/// en: 'Copy'
	String get copy => 'Copy';

	/// en: 'Copied'
	String get copied => 'Copied';

	/// en: 'Sync now'
	String get syncNow => 'Sync now';

	late final Translations$peerSync$status$en status = Translations$peerSync$status$en.internal(_root);

	/// en: 'Sync and delete them'
	String get deleteAnyway => 'Sync and delete them';
}

// Path: home.tabs
class Translations$home$tabs$en {
	Translations$home$tabs$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Home'
	String get home => 'Home';

	/// en: 'Browse'
	String get browse => 'Browse';

	/// en: 'Whiteboard'
	String get whiteboard => 'Whiteboard';

	/// en: 'Settings'
	String get settings => 'Settings';
}

// Path: home.titles
class Translations$home$titles$en {
	Translations$home$titles$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Recent notes'
	String get home => 'Recent notes';

	/// en: 'Browse'
	String get browse => 'Browse';

	/// en: 'Whiteboard'
	String get whiteboard => 'Whiteboard';

	/// en: 'Settings'
	String get settings => 'Settings';
}

// Path: home.tooltips
class Translations$home$tooltips$en {
	Translations$home$tooltips$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'New note'
	String get newNote => 'New note';

	/// en: 'Show update dialog'
	String get showUpdateDialog => 'Show update dialog';

	/// en: 'Export note'
	String get exportNote => 'Export note';
}

// Path: home.create
class Translations$home$create$en {
	Translations$home$create$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'New note'
	String get newNote => 'New note';

	/// en: 'New infinite canvas'
	String get newInfiniteCanvas => 'New infinite canvas';

	/// en: 'Import note'
	String get importNote => 'Import note';
}

// Path: home.newFolder
class Translations$home$newFolder$en {
	Translations$home$newFolder$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'New folder'
	String get newFolder => 'New folder';

	/// en: 'Folder name'
	String get folderName => 'Folder name';

	/// en: 'Create'
	String get create => 'Create';

	/// en: 'Folder name can't be empty'
	String get folderNameEmpty => 'Folder name can\'t be empty';

	/// en: 'Folder name can't contain a slash'
	String get folderNameContainsSlash => 'Folder name can\'t contain a slash';

	/// en: 'Folder already exists'
	String get folderNameExists => 'Folder already exists';
}

// Path: home.renameNote
class Translations$home$renameNote$en {
	Translations$home$renameNote$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Rename note'
	String get renameNote => 'Rename note';

	/// en: 'Note name'
	String get noteName => 'Note name';

	/// en: 'Rename'
	String get rename => 'Rename';

	/// en: 'Note name can't be empty'
	String get noteNameEmpty => 'Note name can\'t be empty';

	/// en: 'A note with this name already exists'
	String get noteNameExists => 'A note with this name already exists';

	/// en: 'Note name contains forbidden characters'
	String get noteNameForbiddenCharacters => 'Note name contains forbidden characters';

	/// en: 'Note name reserved'
	String get noteNameReserved => 'Note name reserved';
}

// Path: home.moveNote
class Translations$home$moveNote$en {
	Translations$home$moveNote$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Move note'
	String get moveNote => 'Move note';

	/// en: 'Move $n notes'
	String moveNotes({required Object n}) => 'Move ${n} notes';

	/// en: 'Move $f'
	String moveName({required Object f}) => 'Move ${f}';

	/// en: 'Move'
	String get move => 'Move';

	/// en: 'Note will be renamed to $newName'
	String renamedTo({required Object newName}) => 'Note will be renamed to ${newName}';

	/// en: 'The following notes will be renamed:'
	String get multipleRenamedTo => 'The following notes will be renamed:';

	/// en: '$n notes will be renamed to avoid conflicts'
	String numberRenamedTo({required Object n}) => '${n} notes will be renamed to avoid conflicts';
}

// Path: home.deleteNoteDialog
class Translations$home$deleteNoteDialog$en {
	Translations$home$deleteNoteDialog$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete $n notes'
	String deleteNotes({required Object n}) => 'Delete ${n} notes';

	/// en: 'Delete $f'
	String deleteName({required Object f}) => 'Delete ${f}';

	/// en: '(one) {Permanently delete the selected note?} (other) {Permanently delete the selected notes?}'
	String confirmDelete({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Permanently delete the selected note?',
		other: 'Permanently delete the selected notes?',
	);

	/// en: 'Delete'
	String get delete => 'Delete';
}

// Path: home.renameFolder
class Translations$home$renameFolder$en {
	Translations$home$renameFolder$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Rename folder'
	String get renameFolder => 'Rename folder';

	/// en: 'Folder name'
	String get folderName => 'Folder name';

	/// en: 'Rename'
	String get rename => 'Rename';

	/// en: 'Folder name can't be empty'
	String get folderNameEmpty => 'Folder name can\'t be empty';

	/// en: 'Folder name can't contain a slash'
	String get folderNameContainsSlash => 'Folder name can\'t contain a slash';

	/// en: 'A folder with this name already exists'
	String get folderNameExists => 'A folder with this name already exists';
}

// Path: home.deleteFolder
class Translations$home$deleteFolder$en {
	Translations$home$deleteFolder$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete folder'
	String get deleteFolder => 'Delete folder';

	/// en: 'Delete $f'
	String deleteName({required Object f}) => 'Delete ${f}';

	/// en: 'Delete'
	String get delete => 'Delete';

	/// en: 'Also delete all notes inside this folder'
	String get alsoDeleteContents => 'Also delete all notes inside this folder';
}

// Path: home.sort
class Translations$home$sort$en {
	Translations$home$sort$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Sort by'
	String get sortBy => 'Sort by';

	/// en: 'Name (A-Z)'
	String get nameAToZ => 'Name (A-Z)';

	/// en: 'Name (Z-A)'
	String get nameZToA => 'Name (Z-A)';

	/// en: 'Edited (Newest first)'
	String get lastModifiedNewToOld => 'Edited (Newest first)';

	/// en: 'Edited (Oldest first)'
	String get lastModifiedOldToNew => 'Edited (Oldest first)';
}

// Path: home.layout
class Translations$home$layout$en {
	Translations$home$layout$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Layout'
	String get layout => 'Layout';

	/// en: 'Masonry grid'
	String get masonryGrid => 'Masonry grid';

	/// en: 'Simple grid'
	String get simpleGrid => 'Simple grid';
}

// Path: sentry.consent
class Translations$sentry$consent$en {
	Translations$sentry$consent$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Help improve SaberPlus?'
	String get title => 'Help improve SaberPlus?';

	late final Translations$sentry$consent$description$en description = Translations$sentry$consent$description$en.internal(_root);
	late final Translations$sentry$consent$answers$en answers = Translations$sentry$consent$answers$en.internal(_root);
}

// Path: settings.prefCategories
class Translations$settings$prefCategories$en {
	Translations$settings$prefCategories$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'General'
	String get general => 'General';

	/// en: 'Writing'
	String get writing => 'Writing';

	/// en: 'Editor'
	String get editor => 'Editor';

	/// en: 'Performance'
	String get performance => 'Performance';

	/// en: 'Advanced'
	String get advanced => 'Advanced';
}

// Path: settings.prefLabels
class Translations$settings$prefLabels$en {
	Translations$settings$prefLabels$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Language'
	String get locale => 'Language';

	/// en: 'App theme'
	String get appTheme => 'App theme';

	/// en: 'Theme type'
	String get platform => 'Theme type';

	/// en: 'Layout type'
	String get layoutSize => 'Layout type';

	/// en: 'Custom accent color'
	String get customAccentColor => 'Custom accent color';

	/// en: 'Atkinson Hyperlegible font'
	String get hyperlegibleFont => 'Atkinson Hyperlegible font';

	/// en: 'Check for SaberPlus updates'
	String get shouldCheckForUpdates => 'Check for SaberPlus updates';

	/// en: 'Faster updates'
	String get shouldAlwaysAlertForUpdates => 'Faster updates';

	/// en: 'Allow insecure connections'
	String get allowInsecureConnections => 'Allow insecure connections';

	/// en: 'Toolbar position'
	String get editorToolbarAlignment => 'Toolbar position';

	/// en: 'Show the toolbar in fullscreen mode'
	String get editorToolbarShowInFullscreen => 'Show the toolbar in fullscreen mode';

	/// en: 'Invert notes in dark mode'
	String get editorAutoInvert => 'Invert notes in dark mode';

	/// en: 'Prefer greyscale colors'
	String get preferGreyscale => 'Prefer greyscale colors';

	/// en: 'Maximum image size'
	String get maxImageSize => 'Maximum image size';

	/// en: 'Auto-clear the whiteboard'
	String get autoClearWhiteboardOnExit => 'Auto-clear the whiteboard';

	/// en: 'Auto-disable the eraser'
	String get disableEraserAfterUse => 'Auto-disable the eraser';

	/// en: 'Hide the finger drawing toggle'
	String get hideFingerDrawingToggle => 'Hide the finger drawing toggle';

	/// en: 'Auto-disable finger drawing'
	String get autoDisableFingerDrawingWhenStylusDetected => 'Auto-disable finger drawing';

	/// en: 'Prompt you to rename new notes'
	String get editorPromptRename => 'Prompt you to rename new notes';

	/// en: 'Don't save preset colors in recent colors'
	String get recentColorsDontSavePresets => 'Don\'t save preset colors in recent colors';

	/// en: 'How many recent colors to store'
	String get recentColorsLength => 'How many recent colors to store';

	/// en: 'Print page indicators'
	String get printPageIndicators => 'Print page indicators';

	/// en: 'Auto-save'
	String get autosave => 'Auto-save';

	/// en: 'Shape recognition delay'
	String get shapeRecognitionDelay => 'Shape recognition delay';

	/// en: 'Auto straighten lines'
	String get autoStraightenLines => 'Auto straighten lines';

	/// en: 'Custom SaberPlus folder'
	String get customDataDir => 'Custom SaberPlus folder';

	/// en: 'Error reporting'
	String get sentry => 'Error reporting';
}

// Path: settings.prefDescriptions
class Translations$settings$prefDescriptions$en {
	Translations$settings$prefDescriptions$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Increases legibility for users with low vision'
	String get hyperlegibleFont => 'Increases legibility for users with low vision';

	/// en: '(Not recommended) Allow SaberPlus to connect to servers with self-signed/untrusted certificates'
	String get allowInsecureConnections => '(Not recommended) Allow SaberPlus to connect to servers with self-signed/untrusted certificates';

	/// en: 'For e-ink displays'
	String get preferGreyscale => 'For e-ink displays';

	/// en: 'Clears the whiteboard after you exit the app'
	String get autoClearWhiteboardOnExit => 'Clears the whiteboard after you exit the app';

	/// en: 'Automatically switches back to the pen after using the eraser'
	String get disableEraserAfterUse => 'Automatically switches back to the pen after using the eraser';

	/// en: 'Larger images will be compressed'
	String get maxImageSize => 'Larger images will be compressed';

	late final Translations$settings$prefDescriptions$hideFingerDrawing$en hideFingerDrawing = Translations$settings$prefDescriptions$hideFingerDrawing$en.internal(_root);

	/// en: 'Turn off finger drawing when a stylus is detected'
	String get autoDisableFingerDrawingWhenStylusDetected => 'Turn off finger drawing when a stylus is detected';

	/// en: 'You can always rename notes later'
	String get editorPromptRename => 'You can always rename notes later';

	/// en: 'Show page indicators in exports'
	String get printPageIndicators => 'Show page indicators in exports';

	/// en: 'Auto-save after a short delay, or never'
	String get autosave => 'Auto-save after a short delay, or never';

	/// en: 'How often to update the shape preview'
	String get shapeRecognitionDelay => 'How often to update the shape preview';

	/// en: 'Straightens long lines without having to use the shape pen'
	String get autoStraightenLines => 'Straightens long lines without having to use the shape pen';

	/// en: 'Tell me about updates as soon as they're available'
	String get shouldAlwaysAlertForUpdates => 'Tell me about updates as soon as they\'re available';

	late final Translations$settings$prefDescriptions$sentry$en sentry = Translations$settings$prefDescriptions$sentry$en.internal(_root);
}

// Path: settings.themeModes
class Translations$settings$themeModes$en {
	Translations$settings$themeModes$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'System'
	String get system => 'System';

	/// en: 'Light'
	String get light => 'Light';

	/// en: 'Dark'
	String get dark => 'Dark';
}

// Path: settings.layoutSizes
class Translations$settings$layoutSizes$en {
	Translations$settings$layoutSizes$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Auto'
	String get auto => 'Auto';

	/// en: 'Phone'
	String get phone => 'Phone';

	/// en: 'Tablet'
	String get tablet => 'Tablet';
}

// Path: settings.accentColorPicker
class Translations$settings$accentColorPicker$en {
	Translations$settings$accentColorPicker$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Pick a color'
	String get pickAColor => 'Pick a color';
}

// Path: settings.reset
class Translations$settings$reset$en {
	Translations$settings$reset$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Reset this setting?'
	String get title => 'Reset this setting?';

	/// en: 'Reset'
	String get button => 'Reset';
}

// Path: settings.customDataDir
class Translations$settings$customDataDir$en {
	Translations$settings$customDataDir$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Cancel'
	String get cancel => 'Cancel';

	/// en: 'Select'
	String get select => 'Select';

	/// en: 'Selected folder must be empty'
	String get mustBeEmpty => 'Selected folder must be empty';

	/// en: 'Make sure syncing is complete before changing the folder'
	String get mustBeDoneSyncing => 'Make sure syncing is complete before changing the folder';

	/// en: 'This feature is currently only for developers. Using it will likely result in data loss.'
	String get unsupported => 'This feature is currently only for developers. Using it will likely result in data loss.';
}

// Path: login.form
class Translations$login$form$en {
	Translations$login$form$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'By logging in, you agree to the ${linkToPrivacyPolicy(Privacy Policy)}.'
	TextSpan agreeToPrivacyPolicy({required InlineSpanBuilder linkToPrivacyPolicy}) => TextSpan(children: [
		const TextSpan(text: 'By logging in, you agree to the '),
		linkToPrivacyPolicy('Privacy Policy'),
		const TextSpan(text: '.'),
	]);
}

// Path: login.status
class Translations$login$status$en {
	Translations$login$status$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Logged out'
	String get loggedOut => 'Logged out';

	/// en: 'Tap to log in with Nextcloud'
	String get tapToLogin => 'Tap to log in with Nextcloud';

	/// en: 'Hi, $u!'
	String hi({required Object u}) => 'Hi, ${u}!';

	/// en: 'Almost ready for syncing, tap to finish logging in'
	String get almostDone => 'Almost ready for syncing, tap to finish logging in';

	/// en: 'Logged in with Nextcloud'
	String get loggedIn => 'Logged in with Nextcloud';
}

// Path: login.ncLoginStep
class Translations$login$ncLoginStep$en {
	Translations$login$ncLoginStep$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Choose where you want to store your data:'
	String get whereToStoreData => 'Choose where you want to store your data:';

	/// en: 'Saber's Nextcloud server'
	String get saberNcServer => 'Saber\'s Nextcloud server';

	/// en: 'Other Nextcloud server'
	String get otherNcServer => 'Other Nextcloud server';

	/// en: 'Server URL'
	String get serverUrl => 'Server URL';

	/// en: 'Login with Saber'
	String get loginWithSaber => 'Login with Saber';

	/// en: 'Login with Nextcloud'
	String get loginWithNextcloud => 'Login with Nextcloud';

	late final Translations$login$ncLoginStep$loginFlow$en loginFlow = Translations$login$ncLoginStep$loginFlow$en.internal(_root);
}

// Path: login.encLoginStep
class Translations$login$encLoginStep$en {
	Translations$login$encLoginStep$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'To protect your data, please enter your encryption password:'
	String get enterEncPassword => 'To protect your data, please enter your encryption password:';

	/// en: 'New to SaberPlus? Just enter a new encryption password.'
	String get newToSaber => 'New to SaberPlus? Just enter a new encryption password.';

	/// en: 'Encryption password'
	String get encPassword => 'Encryption password';

	/// en: 'Frequently asked questions'
	String get encFaqTitle => 'Frequently asked questions';

	/// en: 'Decryption failed with the provided password. Please try entering it again.'
	String get wrongEncPassword => 'Decryption failed with the provided password. Please try entering it again.';

	/// en: 'Something went wrong connecting to the server. Please try again later.'
	String get connectionFailed => 'Something went wrong connecting to the server. Please try again later.';

	List<dynamic> get encFaq => [
		Translations$login$encLoginStep$encFaq$0$en.internal(_root),
		Translations$login$encLoginStep$encFaq$1$en.internal(_root),
		Translations$login$encLoginStep$encFaq$2$en.internal(_root),
	];
}

// Path: profile.quickLinks
class Translations$profile$quickLinks$en {
	Translations$profile$quickLinks$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Server homepage'
	String get serverHomepage => 'Server homepage';

	/// en: 'Delete account'
	String get deleteAccount => 'Delete account';
}

// Path: profile.faq.0
class Translations$profile$faq$0$en {
	Translations$profile$faq$0$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Will I lose my notes if I log out?'
	String get q => 'Will I lose my notes if I log out?';

	/// en: 'No. Your notes will remain both on your device and on the server. They won't be synced with the server until you log back in. Make sure syncing is complete before logging out so you don't lose any data (see the sync progress on the home screen).'
	String get a => 'No. Your notes will remain both on your device and on the server. They won\'t be synced with the server until you log back in. Make sure syncing is complete before logging out so you don\'t lose any data (see the sync progress on the home screen).';
}

// Path: profile.faq.1
class Translations$profile$faq$1$en {
	Translations$profile$faq$1$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'How do I change my Nextcloud password?'
	String get q => 'How do I change my Nextcloud password?';

	/// en: 'Go to your server website and log in. Then go to Settings > Security > Change password. You'll need to log out and log back in to SaberPlus after changing your password.'
	String get a => 'Go to your server website and log in. Then go to Settings > Security > Change password. You\'ll need to log out and log back in to SaberPlus after changing your password.';
}

// Path: profile.faq.2
class Translations$profile$faq$2$en {
	Translations$profile$faq$2$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'How do I change my encryption password?'
	String get q => 'How do I change my encryption password?';

	/// en: '0. Make sure syncing is complete (see the sync progress on the home screen). 1. Log out of SaberPlus. 2. Go to your server website and delete your 'Saber' folder. This will delete all your notes from the server. 3. Log back in to SaberPlus. You can choose a new encryption password when logging in. 4. Don't forget to log out and log back in to SaberPlus on your other devices too.'
	String get a => '0. Make sure syncing is complete (see the sync progress on the home screen).\n1. Log out of SaberPlus.\n2. Go to your server website and delete your \'Saber\' folder. This will delete all your notes from the server.\n3. Log back in to SaberPlus. You can choose a new encryption password when logging in.\n4. Don\'t forget to log out and log back in to SaberPlus on your other devices too.';
}

// Path: profile.faq.3
class Translations$profile$faq$3$en {
	Translations$profile$faq$3$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'How can I delete my account?'
	String get q => 'How can I delete my account?';

	/// en: 'Tap on the "Delete account" button above, and login if needed. If you are using the official Saber server, your account will be deleted after a 1 week grace period. You can contact me at adilhanney@disroot.org during this period to cancel the deletion. If you are using a third party server, there might not be an option to delete your account: you'll need to consult the server's privacy policy for more information.'
	String get a => 'Tap on the "${_root.profile.quickLinks.deleteAccount}" button above, and login if needed.\nIf you are using the official Saber server, your account will be deleted after a 1 week grace period. You can contact me at adilhanney@disroot.org during this period to cancel the deletion.\nIf you are using a third party server, there might not be an option to delete your account: you\'ll need to consult the server\'s privacy policy for more information.';
}

// Path: editor.toolbar
class Translations$editor$toolbar$en {
	Translations$editor$toolbar$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Toggle colors (Ctrl C)'
	String get toggleColors => 'Toggle colors (Ctrl C)';

	/// en: 'Select'
	String get select => 'Select';

	/// en: 'Toggle eraser (Ctrl E)'
	String get toggleEraser => 'Toggle eraser (Ctrl E)';

	/// en: 'Images'
	String get photo => 'Images';

	/// en: 'Text'
	String get text => 'Text';

	/// en: 'Toggle finger drawing (Ctrl F)'
	String get toggleFingerDrawing => 'Toggle finger drawing (Ctrl F)';

	/// en: 'Undo'
	String get undo => 'Undo';

	/// en: 'Redo'
	String get redo => 'Redo';

	/// en: 'Export (Ctrl Shift S)'
	String get export => 'Export (Ctrl Shift S)';

	/// en: 'Export as:'
	String get exportAs => 'Export as:';

	/// en: 'Toggle fullscreen (F11)'
	String get fullscreen => 'Toggle fullscreen (F11)';
}

// Path: editor.pens
class Translations$editor$pens$en {
	Translations$editor$pens$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Fountain pen'
	String get fountainPen => 'Fountain pen';

	/// en: 'Ballpoint pen'
	String get ballpointPen => 'Ballpoint pen';

	/// en: 'Highlighter'
	String get highlighter => 'Highlighter';

	/// en: 'Pencil'
	String get pencil => 'Pencil';

	/// en: 'Shape pen'
	String get shapePen => 'Shape pen';

	/// en: 'Laser pointer'
	String get laserPointer => 'Laser pointer';
}

// Path: editor.penOptions
class Translations$editor$penOptions$en {
	Translations$editor$penOptions$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Size'
	String get size => 'Size';
}

// Path: editor.colors
class Translations$editor$colors$en {
	Translations$editor$colors$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Color picker'
	String get colorPicker => 'Color picker';

	/// en: 'Custom $b $h'
	String customBrightnessHue({required Object b, required Object h}) => 'Custom ${b} ${h}';

	/// en: 'Custom $h'
	String customHue({required Object h}) => 'Custom ${h}';

	/// en: 'dark'
	String get dark => 'dark';

	/// en: 'light'
	String get light => 'light';

	/// en: 'Black'
	String get black => 'Black';

	/// en: 'Dark grey'
	String get darkGrey => 'Dark grey';

	/// en: 'Grey'
	String get grey => 'Grey';

	/// en: 'Light grey'
	String get lightGrey => 'Light grey';

	/// en: 'White'
	String get white => 'White';

	/// en: 'Red'
	String get red => 'Red';

	/// en: 'Green'
	String get green => 'Green';

	/// en: 'Cyan'
	String get cyan => 'Cyan';

	/// en: 'Blue'
	String get blue => 'Blue';

	/// en: 'Yellow'
	String get yellow => 'Yellow';

	/// en: 'Purple'
	String get purple => 'Purple';

	/// en: 'Pink'
	String get pink => 'Pink';

	/// en: 'Orange'
	String get orange => 'Orange';

	/// en: 'Pastel red'
	String get pastelRed => 'Pastel red';

	/// en: 'Pastel orange'
	String get pastelOrange => 'Pastel orange';

	/// en: 'Pastel yellow'
	String get pastelYellow => 'Pastel yellow';

	/// en: 'Pastel green'
	String get pastelGreen => 'Pastel green';

	/// en: 'Pastel cyan'
	String get pastelCyan => 'Pastel cyan';

	/// en: 'Pastel blue'
	String get pastelBlue => 'Pastel blue';

	/// en: 'Pastel purple'
	String get pastelPurple => 'Pastel purple';

	/// en: 'Pastel pink'
	String get pastelPink => 'Pastel pink';
}

// Path: editor.imageOptions
class Translations$editor$imageOptions$en {
	Translations$editor$imageOptions$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Image options'
	String get title => 'Image options';

	/// en: 'Invertible'
	String get invertible => 'Invertible';

	/// en: 'Download'
	String get download => 'Download';

	/// en: 'Set as background'
	String get setAsBackground => 'Set as background';

	/// en: 'Remove as background'
	String get removeAsBackground => 'Remove as background';

	/// en: 'Delete'
	String get delete => 'Delete';
}

// Path: editor.selectionBar
class Translations$editor$selectionBar$en {
	Translations$editor$selectionBar$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete'
	String get delete => 'Delete';

	/// en: 'Duplicate'
	String get duplicate => 'Duplicate';
}

// Path: editor.menu
class Translations$editor$menu$en {
	Translations$editor$menu$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Clear page $page/$totalPages'
	String clearPage({required Object page, required Object totalPages}) => 'Clear page ${page}/${totalPages}';

	/// en: 'Clear all pages'
	String get clearAllPages => 'Clear all pages';

	/// en: 'Clear canvas'
	String get clearCanvas => 'Clear canvas';

	/// en: 'Insert page below'
	String get insertPage => 'Insert page below';

	/// en: 'Duplicate page'
	String get duplicatePage => 'Duplicate page';

	/// en: 'Delete page'
	String get deletePage => 'Delete page';

	/// en: 'Line height'
	String get lineHeight => 'Line height';

	/// en: 'Also controls the text size for typed notes'
	String get lineHeightDescription => 'Also controls the text size for typed notes';

	/// en: 'Line thickness'
	String get lineThickness => 'Line thickness';

	/// en: 'Background line thickness'
	String get lineThicknessDescription => 'Background line thickness';

	/// en: 'Background image fit'
	String get backgroundImageFit => 'Background image fit';

	/// en: 'Background pattern'
	String get backgroundPattern => 'Background pattern';

	/// en: 'Import'
	String get import => 'Import';

	/// en: 'Watch for updates on the server'
	String get watchServer => 'Watch for updates on the server';

	/// en: 'Editing is disabled while watching the server'
	String get watchServerReadOnly => 'Editing is disabled while watching the server';

	late final Translations$editor$menu$boxFits$en boxFits = Translations$editor$menu$boxFits$en.internal(_root);
	late final Translations$editor$menu$bgPatterns$en bgPatterns = Translations$editor$menu$bgPatterns$en.internal(_root);

	/// en: 'Notes'
	String get plannerNotes => 'Notes';

	/// en: 'Paper color'
	String get paperColor => 'Paper color';

	late final Translations$editor$menu$paperColors$en paperColors = Translations$editor$menu$paperColors$en.internal(_root);
}

// Path: editor.photoPdfError
class Translations$editor$photoPdfError$en {
	Translations$editor$photoPdfError$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Error'
	String get title => 'Error';

	/// en: 'PDF files cannot be added as image. Use "Import > PDF" for that.'
	String get message => 'PDF files cannot be added as image. Use "${_root.editor.menu.import} > PDF" for that.';
}

// Path: editor.readOnlyBanner
class Translations$editor$readOnlyBanner$en {
	Translations$editor$readOnlyBanner$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Read-only mode'
	String get title => 'Read-only mode';

	/// en: 'You are currently watching for updates on the server. Editing is disabled in this mode.'
	String get watchingServer => 'You are currently watching for updates on the server. Editing is disabled in this mode.';

	/// en: 'Failed to load note. It may be corrupted or still being downloaded.'
	String get corrupted => 'Failed to load note. It may be corrupted or still being downloaded.';
}

// Path: editor.versionTooNew
class Translations$editor$versionTooNew$en {
	Translations$editor$versionTooNew$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'This note was edited using a newer version of SaberPlus'
	String get title => 'This note was edited using a newer version of SaberPlus';

	/// en: 'Editing this note may result in some information being lost. Do you want to ignore this and edit it anyway?'
	String get subtitle => 'Editing this note may result in some information being lost. Do you want to ignore this and edit it anyway?';

	/// en: 'Allow editing'
	String get allowEditing => 'Allow editing';
}

// Path: editor.quill
class Translations$editor$quill$en {
	Translations$editor$quill$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Type something here…'
	String get typeSomething => 'Type something here…';
}

// Path: editor.hud
class Translations$editor$hud$en {
	Translations$editor$hud$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Unlock zoom'
	String get unlockZoom => 'Unlock zoom';

	/// en: 'Lock zoom'
	String get lockZoom => 'Lock zoom';

	/// en: 'Enable single-finger panning'
	String get unlockSingleFingerPan => 'Enable single-finger panning';

	/// en: 'Disable single-finger panning'
	String get lockSingleFingerPan => 'Disable single-finger panning';

	/// en: 'Unlock panning to horizontal or vertical'
	String get unlockAxisAlignedPan => 'Unlock panning to horizontal or vertical';

	/// en: 'Lock panning to horizontal or vertical'
	String get lockAxisAlignedPan => 'Lock panning to horizontal or vertical';

	/// en: 'Zoom to fit'
	String get fitContent => 'Zoom to fit';
}

// Path: handwriting.settings
class Translations$handwriting$settings$en {
	Translations$handwriting$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Handwriting recognition'
	String get title => 'Handwriting recognition';

	/// en: 'Recognition language'
	String get language => 'Recognition language';

	/// en: 'Same as app ($language)'
	String languageAuto({required Object language}) => 'Same as app (${language})';

	/// en: 'Language model'
	String get model => 'Language model';

	/// en: 'Not downloaded (about $size MB)'
	String modelNotDownloaded({required Object size}) => 'Not downloaded (about ${size} MB)';

	/// en: 'Not downloaded'
	String get modelNotDownloadedUnknownSize => 'Not downloaded';

	/// en: 'Downloading…'
	String get modelDownloading => 'Downloading…';

	/// en: 'Downloaded. Works offline.'
	String get modelDownloaded => 'Downloaded. Works offline.';

	/// en: 'Couldn't check the language model'
	String get modelCheckFailed => 'Couldn\'t check the language model';

	/// en: 'Download'
	String get download => 'Download';

	/// en: 'Delete'
	String get delete => 'Delete';

	/// en: 'Replace handwriting with text'
	String get replaceStrokes => 'Replace handwriting with text';

	/// en: 'Removes the strokes after converting them'
	String get replaceStrokesDescription => 'Removes the strokes after converting them';
}

// Path: handwriting.download
class Translations$handwriting$download$en {
	Translations$handwriting$download$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Download language model?'
	String get title => 'Download language model?';

	/// en: 'Converting handwriting needs the $language model (about $size MB). After the download, it works offline.'
	String body({required Object language, required Object size}) => 'Converting handwriting needs the ${language} model (about ${size} MB). After the download, it works offline.';

	/// en: 'Converting handwriting needs the $language model. After the download, it works offline.'
	String bodyUnknownSize({required Object language}) => 'Converting handwriting needs the ${language} model. After the download, it works offline.';

	/// en: 'Download'
	String get confirm => 'Download';

	/// en: 'Downloading the $language model…'
	String inProgress({required Object language}) => 'Downloading the ${language} model…';

	/// en: 'Couldn't download the language model. Check your connection and try again.'
	String get failed => 'Couldn\'t download the language model. Check your connection and try again.';
}

// Path: handwriting.result
class Translations$handwriting$result$en {
	Translations$handwriting$result$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Recognized text'
	String get title => 'Recognized text';

	/// en: 'Other readings'
	String get alternatives => 'Other readings';

	/// en: 'Remove handwriting'
	String get removeHandwriting => 'Remove handwriting';

	/// en: 'Insert'
	String get insert => 'Insert';
}

// Path: math.editor
class Translations$math$editor$en {
	Translations$math$editor$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Equation'
	String get title => 'Equation';

	/// en: 'Your handwriting'
	String get handwriting => 'Your handwriting';

	/// en: 'LaTeX'
	String get latex => 'LaTeX';

	/// en: 'Preview'
	String get preview => 'Preview';

	/// en: 'Type some LaTeX'
	String get empty => 'Type some LaTeX';

	/// en: 'Can't typeset this LaTeX'
	String get invalid => 'Can\'t typeset this LaTeX';

	/// en: 'Insert'
	String get insert => 'Insert';

	/// en: 'Save'
	String get save => 'Save';

	/// en: 'LaTeX copied'
	String get copied => 'LaTeX copied';

	/// en: 'Not sure about the underlined symbols. Tap one to swap it in.'
	String get check => 'Not sure about the underlined symbols. Tap one to swap it in.';
}

// Path: math.actions
class Translations$math$actions$en {
	Translations$math$actions$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Try again'
	String get retry => 'Try again';

	/// en: 'Copy LaTeX'
	String get copyLatex => 'Copy LaTeX';

	/// en: 'Type LaTeX instead'
	String get typeLatex => 'Type LaTeX instead';

	/// en: 'Open settings'
	String get openSettings => 'Open settings';
}

// Path: math.solver
class Translations$math$solver$en {
	Translations$math$solver$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Math solver'
	String get title => 'Math solver';

	/// en: 'Turn on on-device math and Answers in settings first'
	String get offInSettings => 'Turn on on-device math and Answers in settings first';
}

// Path: math.errors
class Translations$math$errors$en {
	Translations$math$errors$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Couldn't convert math'
	String get title => 'Couldn\'t convert math';

	/// en: 'Math recognition isn't set up. In Settings, choose a backend or download the on-device model. Or type the LaTeX yourself.'
	String get notSetUp => 'Math recognition isn\'t set up. In Settings, choose a backend or download the on-device model. Or type the LaTeX yourself.';

	/// en: 'Select some handwriting to convert.'
	String get noStrokes => 'Select some handwriting to convert.';

	/// en: 'Couldn't reach the math server at $url. Check that it's running and that this device is on the same network.'
	String unreachable({required Object url}) => 'Couldn\'t reach the math server at ${url}. Check that it\'s running and that this device is on the same network.';

	/// en: 'The math server took too long to respond.'
	String get timeout => 'The math server took too long to respond.';

	/// en: 'The math server rejected the access token. Check it in Settings.'
	String get unauthorized => 'The math server rejected the access token. Check it in Settings.';

	/// en: 'The math server returned an error: $message'
	String server({required Object message}) => 'The math server returned an error: ${message}';

	/// en: 'The math server sent an unexpected response.'
	String get badResponse => 'The math server sent an unexpected response.';

	/// en: 'The on-device math model couldn't run: $message'
	String model({required Object message}) => 'The on-device math model couldn\'t run: ${message}';

	/// en: 'No math was recognized. Try again, or type the LaTeX yourself.'
	String get empty => 'No math was recognized. Try again, or type the LaTeX yourself.';

	/// en: 'Couldn't draw the equation.'
	String get render => 'Couldn\'t draw the equation.';
}

// Path: math.imageOptions
class Translations$math$imageOptions$en {
	Translations$math$imageOptions$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Edit equation'
	String get editEquation => 'Edit equation';
}

// Path: math.pdf
class Translations$math$pdf$en {
	Translations$math$pdf$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Math in the PDF'
	String get title => 'Math in the PDF';

	/// en: 'Handwriting'
	String get handwriting => 'Handwriting';

	/// en: 'As you wrote it.'
	String get handwritingDescription => 'As you wrote it.';

	/// en: 'Typeset'
	String get typeset => 'Typeset';

	/// en: 'Calculations become typeset equations. Your note keeps the handwriting.'
	String get typesetDescription => 'Calculations become typeset equations. Your note keeps the handwriting.';

	/// en: 'Handwriting with hidden LaTeX'
	String get hiddenLatex => 'Handwriting with hidden LaTeX';

	/// en: 'Looks like your handwriting, with the LaTeX as invisible text you can search and copy.'
	String get hiddenLatexDescription => 'Looks like your handwriting, with the LaTeX as invisible text you can search and copy.';
}

// Path: math.graph
class Translations$math$graph$en {
	Translations$math$graph$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Graph'
	String get button => 'Graph';

	/// en: 'Graph'
	String get title => 'Graph';

	/// en: 'Open graph'
	String get open => 'Open graph';

	/// en: 'Reset view'
	String get resetView => 'Reset view';

	/// en: 'Select a function you wrote, like y = 2x + 1.'
	String get noStrokes => 'Select a function you wrote, like y = 2x + 1.';

	/// en: 'Can't graph this. Write something like y = 2x + 1, or z = x² − y² for a 3D graph.'
	String get notGraphable => 'Can\'t graph this. Write something like y = 2x + 1, or z = x² − y² for a 3D graph.';

	/// en: 'A graph can't have both 2D and 3D functions. Select only the handwriting to make a new graph.'
	String get mixed => 'A graph can\'t have both 2D and 3D functions. Select only the handwriting to make a new graph.';

	/// en: 'Couldn't draw the graph.'
	String get render => 'Couldn\'t draw the graph.';
}

// Path: math.settings
class Translations$math$settings$en {
	Translations$math$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Math recognition'
	String get title => 'Math recognition';

	/// en: 'Recognition backend'
	String get backend => 'Recognition backend';

	/// en: 'Where handwritten math is sent to be converted to LaTeX. Nothing is sent while this is off.'
	String get backendDescription => 'Where handwritten math is sent to be converted to LaTeX. Nothing is sent while this is off.';

	late final Translations$math$settings$backends$en backends = Translations$math$settings$backends$en.internal(_root);
	late final Translations$math$settings$model$en model = Translations$math$settings$model$en.internal(_root);

	/// en: 'Server URL'
	String get serverUrl => 'Server URL';

	/// en: 'The address of your math server, e.g. http://192.168.1.20:8765'
	String get serverUrlDescription => 'The address of your math server, e.g. http://192.168.1.20:8765';

	/// en: 'Access token'
	String get token => 'Access token';

	/// en: 'Optional. Must match SABER_MATH_TOKEN on the server.'
	String get tokenDescription => 'Optional. Must match SABER_MATH_TOKEN on the server.';

	/// en: 'Test connection'
	String get testConnection => 'Test connection';

	/// en: 'Connected to the math server ($engine)'
	String connected({required Object engine}) => 'Connected to the math server (${engine})';

	/// en: 'Enter a URL starting with http:// or https://'
	String get invalidUrl => 'Enter a URL starting with http:// or https://';

	/// en: 'Replace handwriting'
	String get replaceStrokes => 'Replace handwriting';

	/// en: 'Remove the handwriting after converting it. If off, the equation is placed below it.'
	String get replaceStrokesDescription => 'Remove the handwriting after converting it. If off, the equation is placed below it.';

	/// en: 'Convert automatically'
	String get autoConvert => 'Convert automatically';

	/// en: 'When you pause writing, handwriting that is clearly math becomes an equation. Undo brings the ink back. Anything uncertain is left for you to convert.'
	String get autoConvertDescription => 'When you pause writing, handwriting that is clearly math becomes an equation. Undo brings the ink back. Anything uncertain is left for you to convert.';

	/// en: 'Answers'
	String get answers => 'Answers';

	/// en: 'Write a calculation ending in = and pause: the answer appears in your handwriting. Define variables like x = 5 to use below. Answers update as you edit. Works in notes where you turn on the math solver, in the ✨ menu.'
	String get answersDescription => 'Write a calculation ending in = and pause: the answer appears in your handwriting. Define variables like x = 5 to use below. Answers update as you edit. Works in notes where you turn on the math solver, in the ✨ menu.';

	/// en: 'Solve equations'
	String get solve => 'Solve equations';

	/// en: 'With Answers on, write an equation with one unknown, like 2x + 3 = 7, and pause: the solution appears after it. Steps that repeat the same solution are left alone.'
	String get solveDescription => 'With Answers on, write an equation with one unknown, like 2x + 3 = 7, and pause: the solution appears after it. Steps that repeat the same solution are left alone.';
}

// Path: tables.size
class Translations$tables$size$en {
	Translations$tables$size$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'New table'
	String get title => 'New table';

	/// en: 'Rows'
	String get rows => 'Rows';

	/// en: 'Columns'
	String get columns => 'Columns';

	/// en: 'Fewer rows'
	String get fewerRows => 'Fewer rows';

	/// en: 'More rows'
	String get moreRows => 'More rows';

	/// en: 'Fewer columns'
	String get fewerColumns => 'Fewer columns';

	/// en: 'More columns'
	String get moreColumns => 'More columns';

	/// en: 'Create'
	String get create => 'Create';
}

// Path: tables.editor
class Translations$tables$editor$en {
	Translations$tables$editor$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Table'
	String get title => 'Table';

	/// en: 'Add row below'
	String get addRow => 'Add row below';

	/// en: 'Delete row'
	String get deleteRow => 'Delete row';

	/// en: 'Add column to the right'
	String get addColumn => 'Add column to the right';

	/// en: 'Delete column'
	String get deleteColumn => 'Delete column';

	/// en: 'Insert'
	String get insert => 'Insert';

	/// en: 'Save'
	String get save => 'Save';
}

// Path: ai.working
class Translations$ai$working$en {
	Translations$ai$working$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Summarizing…'
	String get summarize => 'Summarizing…';

	/// en: 'Formatting…'
	String get format => 'Formatting…';

	/// en: 'Translating…'
	String get translate => 'Translating…';

	/// en: 'Checking spelling…'
	String get spellCheck => 'Checking spelling…';
}

// Path: ai.result
class Translations$ai$result$en {
	Translations$ai$result$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Summary'
	String get summary => 'Summary';

	/// en: 'Translation'
	String get translation => 'Translation';

	/// en: 'Formatted text'
	String get formatted => 'Formatted text';

	/// en: 'Applying replaces the text. You can undo it.'
	String get formatHint => 'Applying replaces the text. You can undo it.';

	/// en: 'Copy'
	String get copy => 'Copy';

	/// en: 'Copied'
	String get copied => 'Copied';

	/// en: 'Insert'
	String get insert => 'Insert';

	/// en: 'Insert on a new page'
	String get insertOnNewPage => 'Insert on a new page';

	/// en: 'Apply'
	String get apply => 'Apply';

	/// en: 'This note is long, so only its first $count characters were used.'
	String truncated({required Object count}) => 'This note is long, so only its first ${count} characters were used.';
}

// Path: ai.empty
class Translations$ai$empty$en {
	Translations$ai$empty$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'There's no text in this note yet.'
	String get note => 'There\'s no text in this note yet.';

	/// en: 'There's no typed text to format here.'
	String get typed => 'There\'s no typed text to format here.';

	/// en: 'No text was found in the selection.'
	String get selection => 'No text was found in the selection.';
}

// Path: ai.translateDialog
class Translations$ai$translateDialog$en {
	Translations$ai$translateDialog$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Translate'
	String get title => 'Translate';

	/// en: 'To'
	String get to => 'To';

	/// en: 'Translate'
	String get translate => 'Translate';
}

// Path: ai.spelling
class Translations$ai$spelling$en {
	Translations$ai$spelling$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Spelling'
	String get title => 'Spelling';

	/// en: 'Typed text'
	String get typed => 'Typed text';

	/// en: 'Handwriting'
	String get handwriting => 'Handwriting';

	/// en: 'Suggestions only. Your handwriting stays as it is.'
	String get handwritingHint => 'Suggestions only. Your handwriting stays as it is.';

	/// en: 'No spelling mistakes found.'
	String get none => 'No spelling mistakes found.';

	/// en: 'No suggestions'
	String get noSuggestions => 'No suggestions';

	/// en: 'Fixed'
	String get fixed => 'Fixed';

	/// en: 'The text changed, so this can't be fixed here.'
	String get changed => 'The text changed, so this can\'t be fixed here.';

	/// en: 'This device has no spell checker that SaberPlus can use. Choose an AI assistant in Settings to check spelling.'
	String get unavailable => 'This device has no spell checker that SaberPlus can use. Choose an AI assistant in Settings to check spelling.';
}

// Path: ai.setup
class Translations$ai$setup$en {
	Translations$ai$setup$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Set up an AI assistant'
	String get title => 'Set up an AI assistant';

	/// en: '$tool needs an AI assistant. In Settings, choose Claude, ChatGPT or your own server.'
	String body({required Object tool}) => '${tool} needs an AI assistant. In Settings, choose Claude, ChatGPT or your own server.';

	/// en: 'Open settings'
	String get openSettings => 'Open settings';
}

// Path: ai.errors
class Translations$ai$errors$en {
	Translations$ai$errors$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Something went wrong'
	String get title => 'Something went wrong';

	/// en: 'The AI assistant isn't fully set up. Check the API key, server address and model in Settings.'
	String get notConfigured => 'The AI assistant isn\'t fully set up. Check the API key, server address and model in Settings.';

	/// en: '$service rejected the API key. Check it in Settings.'
	String unauthorized({required Object service}) => '${service} rejected the API key. Check it in Settings.';

	/// en: '$service couldn't find the model. Check the model and the server address in Settings.'
	String notFound({required Object service}) => '${service} couldn\'t find the model. Check the model and the server address in Settings.';

	/// en: '$service is limiting requests or your spending limit was reached. Wait a moment and try again.'
	String rateLimited({required Object service}) => '${service} is limiting requests or your spending limit was reached. Wait a moment and try again.';

	/// en: 'Couldn't reach $service. Check your internet connection.'
	String unreachable({required Object service}) => 'Couldn\'t reach ${service}. Check your internet connection.';

	/// en: '$service took too long to respond.'
	String timeout({required Object service}) => '${service} took too long to respond.';

	/// en: 'This text is too long for $service. Try a shorter selection.'
	String tooLong({required Object service}) => 'This text is too long for ${service}. Try a shorter selection.';

	/// en: '$service declined this request.'
	String refused({required Object service}) => '${service} declined this request.';

	/// en: '$service is busy or unavailable. Try again later.'
	String unavailable({required Object service}) => '${service} is busy or unavailable. Try again later.';

	/// en: '$service returned an error: $message'
	String server({required Object service, required Object message}) => '${service} returned an error: ${message}';

	/// en: '$service sent an unexpected response.'
	String badResponse({required Object service}) => '${service} sent an unexpected response.';

	/// en: 'Couldn't translate the text.'
	String get translationFailed => 'Couldn\'t translate the text.';

	/// en: 'Try again'
	String get retry => 'Try again';
}

// Path: ai.settings
class Translations$ai$settings$en {
	Translations$ai$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'AI assistant'
	String get title => 'AI assistant';

	/// en: 'AI assistant'
	String get provider => 'AI assistant';

	/// en: 'Summarizes, formats, translates and checks spelling with the service you choose. Nothing is sent while this is off, and text is only sent when you use a writing tool.'
	String get providerDescription => 'Summarizes, formats, translates and checks spelling with the service you choose. Nothing is sent while this is off, and text is only sent when you use a writing tool.';

	late final Translations$ai$settings$providers$en providers = Translations$ai$settings$providers$en.internal(_root);
	late final Translations$ai$settings$services$en services = Translations$ai$settings$services$en.internal(_root);
	late final Translations$ai$settings$consent$en consent = Translations$ai$settings$consent$en.internal(_root);

	/// en: 'API key'
	String get apiKey => 'API key';

	/// en: 'Stored only on this device. Create one at console.anthropic.com. Usage is billed to your Anthropic account.'
	String get claudeKeyDescription => 'Stored only on this device. Create one at console.anthropic.com. Usage is billed to your Anthropic account.';

	/// en: 'Stored only on this device. Create one at platform.openai.com. Usage is billed to your OpenAI account.'
	String get openAiKeyDescription => 'Stored only on this device. Create one at platform.openai.com. Usage is billed to your OpenAI account.';

	/// en: 'Model'
	String get model => 'Model';

	/// en: 'Opus is the most capable, Haiku the fastest and cheapest.'
	String get claudeModelDescription => 'Opus is the most capable, Haiku the fastest and cheapest.';

	/// en: 'The OpenAI model to use, e.g. $model'
	String openAiModelDescription({required Object model}) => 'The OpenAI model to use, e.g. ${model}';

	/// en: 'Server URL'
	String get customUrl => 'Server URL';

	/// en: 'An OpenAI-compatible API, e.g. http://192.168.1.20:11434/v1 for Ollama or http://192.168.1.20:1234/v1 for LM Studio.'
	String get customUrlDescription => 'An OpenAI-compatible API, e.g. http://192.168.1.20:11434/v1 for Ollama or http://192.168.1.20:1234/v1 for LM Studio.';

	/// en: 'API key'
	String get customKey => 'API key';

	/// en: 'Optional. Sent as a bearer token.'
	String get customKeyDescription => 'Optional. Sent as a bearer token.';

	/// en: 'The model's name on your server, e.g. llama3.2'
	String get customModelDescription => 'The model\'s name on your server, e.g. llama3.2';

	/// en: 'Test connection'
	String get testConnection => 'Test connection';

	/// en: 'Checks the key, address and model. No note text is sent.'
	String get testConnectionDescription => 'Checks the key, address and model. No note text is sent.';

	/// en: 'Connected to $service.'
	String connected({required Object service}) => 'Connected to ${service}.';

	/// en: 'Enter a URL starting with http:// or https://'
	String get invalidUrl => 'Enter a URL starting with http:// or https://';

	/// en: 'Without an AI assistant, Check spelling uses your device's spell checker, where available.'
	String get offline => 'Without an AI assistant, Check spelling uses your device\'s spell checker, where available.';
}

// Path: quickNote.settings
class Translations$quickNote$settings$en {
	Translations$quickNote$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Quick note'
	String get title => 'Quick note';

	/// en: 'Default notes app'
	String get notesRole => 'Default notes app';

	/// en: 'Make SaberPlus the app that opens when you start a note from your stylus or the lock screen'
	String get notesRoleDescription => 'Make SaberPlus the app that opens when you start a note from your stylus or the lock screen';

	/// en: 'SaberPlus opens when you start a note from your stylus or the lock screen'
	String get notesRoleHeld => 'SaberPlus opens when you start a note from your stylus or the lock screen';

	/// en: 'Quick note tile'
	String get tile => 'Quick note tile';

	/// en: 'Add a tile to Quick Settings that starts a new note, even on the lock screen'
	String get tileDescription => 'Add a tile to Quick Settings that starts a new note, even on the lock screen';

	/// en: 'To start a new note from Quick Settings, even on the lock screen, edit Quick Settings and add the Quick note tile'
	String get tileManually => 'To start a new note from Quick Settings, even on the lock screen, edit Quick Settings and add the Quick note tile';

	/// en: 'The Quick note tile is in Quick Settings'
	String get tileAdded => 'The Quick note tile is in Quick Settings';
}

// Path: search.matched
class Translations$search$matched$en {
	Translations$search$matched$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Title'
	String get title => 'Title';

	/// en: 'Tag'
	String get tag => 'Tag';

	/// en: 'Text'
	String get text => 'Text';

	/// en: 'Handwriting'
	String get handwriting => 'Handwriting';

	/// en: 'Equation'
	String get math => 'Equation';

	/// en: 'Graph'
	String get graph => 'Graph';

	/// en: 'Photo text'
	String get photoText => 'Photo text';

	/// en: 'Recording'
	String get recording => 'Recording';
}

// Path: audio.transcript
class Translations$audio$transcript$en {
	Translations$audio$transcript$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Transcribe'
	String get transcribe => 'Transcribe';

	/// en: 'Continue transcribing'
	String get resume => 'Continue transcribing';

	/// en: 'Transcribing… $percent%'
	String transcribing({required Object percent}) => 'Transcribing… ${percent}%';

	/// en: 'Couldn't transcribe: $message'
	String failed({required Object message}) => 'Couldn\'t transcribe: ${message}';

	/// en: 'No speech found'
	String get noSpeech => 'No speech found';

	/// en: 'Download the speech-to-text model?'
	String get downloadTitle => 'Download the speech-to-text model?';

	/// en: 'Recordings are transcribed on this device with OpenAI's Whisper (small). The model is downloaded once from huggingface.co: $size, so use Wi-Fi. Your audio never leaves this device.'
	String downloadMessage({required Object size}) => 'Recordings are transcribed on this device with OpenAI\'s Whisper (small). The model is downloaded once from huggingface.co: ${size}, so use Wi-Fi. Your audio never leaves this device.';

	/// en: 'Download'
	String get download => 'Download';

	/// en: 'Downloading the speech-to-text model… $percent%'
	String downloading({required Object percent}) => 'Downloading the speech-to-text model… ${percent}%';

	/// en: 'Couldn't download the speech-to-text model: $message'
	String downloadFailed({required Object message}) => 'Couldn\'t download the speech-to-text model: ${message}';
}

// Path: audio.settings
class Translations$audio$settings$en {
	Translations$audio$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Audio recordings'
	String get title => 'Audio recordings';

	/// en: 'Speech-to-text model'
	String get model => 'Speech-to-text model';

	/// en: 'Download speech-to-text model'
	String get download => 'Download speech-to-text model';

	/// en: 'Downloaded ($size). Your audio never leaves this device.'
	String installed({required Object size}) => 'Downloaded (${size}). Your audio never leaves this device.';

	/// en: 'Needed to transcribe recordings. Downloaded once ($size) from huggingface.co.'
	String notInstalled({required Object size}) => 'Needed to transcribe recordings. Downloaded once (${size}) from huggingface.co.';

	/// en: 'Delete speech-to-text model'
	String get delete => 'Delete speech-to-text model';

	/// en: 'Transcribe automatically'
	String get autoTranscribe => 'Transcribe automatically';

	/// en: 'Transcribe new recordings when they stop, if the model is downloaded'
	String get autoTranscribeDescription => 'Transcribe new recordings when they stop, if the model is downloaded';
}

// Path: peerSync.status
class Translations$peerSync$status$en {
	Translations$peerSync$status$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Address: $address'
	String serving({required Object address}) => 'Address: ${address}';

	/// en: 'Tailscale isn't on. Turn it on to sync; SaberPlus keeps looking.'
	String get noTailscale => 'Tailscale isn\'t on. Turn it on to sync; SaberPlus keeps looking.';

	/// en: 'Couldn't start syncing: $message'
	String serverFailed({required Object message}) => 'Couldn\'t start syncing: ${message}';

	/// en: 'Syncing…'
	String get syncing => 'Syncing…';

	/// en: 'Not synced yet'
	String get neverSynced => 'Not synced yet';

	/// en: 'Synced at $time: $sent sent, $received received, $deleted deleted'
	String synced({required Object time, required Object sent, required Object received, required Object deleted}) => 'Synced at ${time}: ${sent} sent, ${received} received, ${deleted} deleted';

	/// en: 'Fill in the server's address and pairing code'
	String get notSetUp => 'Fill in the server\'s address and pairing code';

	/// en: 'Couldn't reach the server. Make sure it's on, or SaberPlus is open on the computer, and that this device can reach it, for example over Tailscale.'
	String get unreachable => 'Couldn\'t reach the server. Make sure it\'s on, or SaberPlus is open on the computer, and that this device can reach it, for example over Tailscale.';

	/// en: 'The pairing code doesn't match the one on the server'
	String get wrongCode => 'The pairing code doesn\'t match the one on the server';

	/// en: 'The server gave an unexpected answer ($status). Update SaberPlus and the server.'
	String badResponse({required Object status}) => 'The server gave an unexpected answer (${status}). Update SaberPlus and the server.';

	/// en: 'Stopped a sync that would delete $n notes on this device. Nothing was changed.'
	String tooManyHere({required Object n}) => 'Stopped a sync that would delete ${n} notes on this device. Nothing was changed.';

	/// en: 'Stopped a sync that would delete $n notes on the server. Nothing was changed.'
	String tooManyThere({required Object n}) => 'Stopped a sync that would delete ${n} notes on the server. Nothing was changed.';

	/// en: 'Couldn't sync: $message'
	String failed({required Object message}) => 'Couldn\'t sync: ${message}';
}

// Path: sentry.consent.description
class Translations$sentry$consent$description$en {
	Translations$sentry$consent$description$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Would you like to automatically report unexpected errors? This helps me identify and fix issues faster.'
	String get question => 'Would you like to automatically report unexpected errors? This helps me identify and fix issues faster.';

	/// en: 'The reports may contain information about the error and your device. I've made every effort to filter out personal data but some may remain.'
	String get scope => 'The reports may contain information about the error and your device. I\'ve made every effort to filter out personal data but some may remain.';

	/// en: 'If you grant consent, error reporting will be enabled after you restart the app.'
	String get currentlyOff => 'If you grant consent, error reporting will be enabled after you restart the app.';

	/// en: 'If you revoke consent, please restart the app to disable error reporting.'
	String get currentlyOn => 'If you revoke consent, please restart the app to disable error reporting.';

	/// en: 'Learn more in the ${link(privacy policy)}.'
	TextSpan learnMoreInPrivacyPolicy({required InlineSpanBuilder link}) => TextSpan(children: [
		const TextSpan(text: 'Learn more in the '),
		link('privacy policy'),
		const TextSpan(text: '.'),
	]);
}

// Path: sentry.consent.answers
class Translations$sentry$consent$answers$en {
	Translations$sentry$consent$answers$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Yes'
	String get yes => 'Yes';

	/// en: 'No'
	String get no => 'No';

	/// en: 'Ask me later'
	String get later => 'Ask me later';
}

// Path: settings.prefDescriptions.hideFingerDrawing
class Translations$settings$prefDescriptions$hideFingerDrawing$en {
	Translations$settings$prefDescriptions$hideFingerDrawing$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Prevents accidental toggling'
	String get shown => 'Prevents accidental toggling';

	/// en: 'Finger drawing is fixed as enabled'
	String get fixedOn => 'Finger drawing is fixed as enabled';

	/// en: 'Finger drawing is fixed as disabled'
	String get fixedOff => 'Finger drawing is fixed as disabled';
}

// Path: settings.prefDescriptions.sentry
class Translations$settings$prefDescriptions$sentry$en {
	Translations$settings$prefDescriptions$sentry$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Active'
	String get active => 'Active';

	/// en: 'Inactive'
	String get inactive => 'Inactive';

	/// en: 'Active until you restart the app'
	String get activeUntilRestart => 'Active until you restart the app';

	/// en: 'Inactive until you restart the app'
	String get inactiveUntilRestart => 'Inactive until you restart the app';
}

// Path: login.ncLoginStep.loginFlow
class Translations$login$ncLoginStep$loginFlow$en {
	Translations$login$ncLoginStep$loginFlow$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Please authorize SaberPlus to access your Nextcloud account'
	String get pleaseAuthorize => 'Please authorize SaberPlus to access your Nextcloud account';

	/// en: 'Please follow the prompts in the Nextcloud interface'
	String get followPrompts => 'Please follow the prompts in the Nextcloud interface';

	/// en: 'Login page didn't open? Click here'
	String get browserDidntOpen => 'Login page didn\'t open? Click here';
}

// Path: login.encLoginStep.encFaq.0
class Translations$login$encLoginStep$encFaq$0$en {
	Translations$login$encLoginStep$encFaq$0$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'What is an encryption password? Why use two passwords?'
	String get q => 'What is an encryption password? Why use two passwords?';

	/// en: 'The Nextcloud password is used to access the cloud. The encryption password "scrambles" your data before it ever reaches the cloud. Even if someone gains access to your Nextcloud account, your notes will remain safe and encrypted with a separate password. This provides you a second layer of security to protect your data. No-one can access your notes on the server without your encryption password, but this also means that if you forget your encryption password, you will lose access to your data.'
	String get a => 'The Nextcloud password is used to access the cloud. The encryption password "scrambles" your data before it ever reaches the cloud.\nEven if someone gains access to your Nextcloud account, your notes will remain safe and encrypted with a separate password. This provides you a second layer of security to protect your data.\nNo-one can access your notes on the server without your encryption password, but this also means that if you forget your encryption password, you will lose access to your data.';
}

// Path: login.encLoginStep.encFaq.1
class Translations$login$encLoginStep$encFaq$1$en {
	Translations$login$encLoginStep$encFaq$1$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'I haven't set an encryption password yet. Where do I get it?'
	String get q => 'I haven\'t set an encryption password yet. Where do I get it?';

	/// en: 'Choose a new encryption password and enter it above. SaberPlus will generate your encryption keys from this password automatically.'
	String get a => 'Choose a new encryption password and enter it above.\nSaberPlus will generate your encryption keys from this password automatically.';
}

// Path: login.encLoginStep.encFaq.2
class Translations$login$encLoginStep$encFaq$2$en {
	Translations$login$encLoginStep$encFaq$2$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Can I use the same password as my Nextcloud account?'
	String get q => 'Can I use the same password as my Nextcloud account?';

	/// en: 'Yes, but keep in mind that it would be easier for the server administrator or someone else to access your notes if they gain access to your Nextcloud account.'
	String get a => 'Yes, but keep in mind that it would be easier for the server administrator or someone else to access your notes if they gain access to your Nextcloud account.';
}

// Path: editor.menu.boxFits
class Translations$editor$menu$boxFits$en {
	Translations$editor$menu$boxFits$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Stretch'
	String get fill => 'Stretch';

	/// en: 'Cover'
	String get cover => 'Cover';

	/// en: 'Contain'
	String get contain => 'Contain';
}

// Path: editor.menu.bgPatterns
class Translations$editor$menu$bgPatterns$en {
	Translations$editor$menu$bgPatterns$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Blank'
	String get none => 'Blank';

	/// en: 'College-ruled'
	String get college => 'College-ruled';

	/// en: 'College-ruled (Reverse)'
	String get collegeRtl => 'College-ruled (Reverse)';

	/// en: 'Lined'
	String get lined => 'Lined';

	/// en: 'Grid'
	String get grid => 'Grid';

	/// en: 'Dots'
	String get dots => 'Dots';

	/// en: 'Staffs'
	String get staffs => 'Staffs';

	/// en: 'Tablature'
	String get tablature => 'Tablature';

	/// en: 'Cornell'
	String get cornell => 'Cornell';

	/// en: 'Graph paper'
	String get graph => 'Graph paper';

	/// en: 'Coordinate plane'
	String get coordinate => 'Coordinate plane';

	/// en: 'Polar'
	String get polar => 'Polar';

	/// en: 'Isometric'
	String get isometric => 'Isometric';

	/// en: 'Handwriting practice'
	String get handwriting => 'Handwriting practice';

	/// en: 'Checklist'
	String get checklist => 'Checklist';

	/// en: 'Weekly planner'
	String get planner => 'Weekly planner';
}

// Path: editor.menu.paperColors
class Translations$editor$menu$paperColors$en {
	Translations$editor$menu$paperColors$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'White'
	String get white => 'White';

	/// en: 'Cream'
	String get cream => 'Cream';

	/// en: 'Yellow'
	String get yellow => 'Yellow';

	/// en: 'Blue'
	String get blue => 'Blue';

	/// en: 'Green'
	String get green => 'Green';

	/// en: 'Grey'
	String get grey => 'Grey';
}

// Path: math.settings.backends
class Translations$math$settings$backends$en {
	Translations$math$settings$backends$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Off'
	String get off => 'Off';

	/// en: 'Self-hosted server'
	String get server => 'Self-hosted server';

	/// en: 'On this device'
	String get onDevice => 'On this device';
}

// Path: math.settings.model
class Translations$math$settings$model$en {
	Translations$math$settings$model$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'On-device model'
	String get title => 'On-device model';

	/// en: 'Download it once ($size, use Wi-Fi) from huggingface.co. Your handwriting never leaves this device. With Answers or automatic conversion on, it downloads when you first write.'
	String notInstalled({required Object size}) => 'Download it once (${size}, use Wi-Fi) from huggingface.co. Your handwriting never leaves this device. With Answers or automatic conversion on, it downloads when you first write.';

	/// en: 'Installed ($size). Your handwriting never leaves this device.'
	String installed({required Object size}) => 'Installed (${size}). Your handwriting never leaves this device.';

	/// en: 'Downloading… $percent%'
	String downloading({required Object percent}) => 'Downloading… ${percent}%';

	/// en: 'Download failed: $message'
	String failed({required Object message}) => 'Download failed: ${message}';

	/// en: 'Download model'
	String get download => 'Download model';

	/// en: 'Delete model'
	String get delete => 'Delete model';
}

// Path: ai.settings.providers
class Translations$ai$settings$providers$en {
	Translations$ai$settings$providers$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Off'
	String get off => 'Off';

	/// en: 'Claude'
	String get claude => 'Claude';

	/// en: 'ChatGPT'
	String get openAi => 'ChatGPT';

	/// en: 'Custom server'
	String get custom => 'Custom server';
}

// Path: ai.settings.services
class Translations$ai$settings$services$en {
	Translations$ai$settings$services$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Anthropic (Claude)'
	String get claude => 'Anthropic (Claude)';

	/// en: 'OpenAI (ChatGPT)'
	String get openAi => 'OpenAI (ChatGPT)';

	/// en: 'your server'
	String get custom => 'your server';
}

// Path: ai.settings.consent
class Translations$ai$settings$consent$en {
	Translations$ai$settings$consent$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Send text to $service?'
	String title({required Object service}) => 'Send text to ${service}?';

	/// en: 'When you use a writing tool (Summarize, Format text, Translate or Check spelling), the text you chose is sent to $service. That can include typed text, recognized handwriting, equations, and text from images and recordings. Nothing is sent until you use a tool. $service handles the text under its own privacy policy and may charge you for its use.'
	String body({required Object service}) => 'When you use a writing tool (Summarize, Format text, Translate or Check spelling), the text you chose is sent to ${service}. That can include typed text, recognized handwriting, equations, and text from images and recordings. Nothing is sent until you use a tool. ${service} handles the text under its own privacy policy and may charge you for its use.';

	/// en: 'Turn on'
	String get confirm => 'Turn on';
}
