// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Flash Dox';

  @override
  String get navHome => 'Home';

  @override
  String get navSettings => 'Settings';

  @override
  String get navScan => 'Scan';

  @override
  String get homeTitle => 'Flash Dox';

  @override
  String get homeQuickActions => 'Quick actions';

  @override
  String get homeRecentActivity => 'Recent activity';

  @override
  String get homeSearchHint => 'Search documents';

  @override
  String get homeEmptyTitle => 'No scans yet';

  @override
  String get homeEmptyBody =>
      'Tap the camera button to scan your first document, or import photos from your gallery.';

  @override
  String get homeImport => 'Import';

  @override
  String get homeImportGallery => 'From gallery';

  @override
  String get homeImportFiles => 'From files';

  @override
  String get modeDocument => 'Document';

  @override
  String get modeIdCard => 'ID card';

  @override
  String get modePassport => 'Passport';

  @override
  String get activityCreated => 'Scanned';

  @override
  String get activityEdited => 'Edited';

  @override
  String get activitySharedPdf => 'Shared as PDF';

  @override
  String get activitySharedImages => 'Shared as images';

  @override
  String get activitySavedToPhone => 'Saved to phone';

  @override
  String get activityTextCopied => 'Text copied';

  @override
  String get activityPrintLayout => 'Print layout created';

  @override
  String pagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get cameraTitle => 'Scan';

  @override
  String get cameraFlashOn => 'Flash on';

  @override
  String get cameraFlashOff => 'Flash off';

  @override
  String get cameraFlashAuto => 'Flash auto';

  @override
  String get cameraFlashTorch => 'Light stays on';

  @override
  String get cameraTooDark => 'Too dark · tap ⚡ for light';

  @override
  String get cameraGlare => 'Glare on the card · tilt it a little';

  @override
  String get cameraGuideFront => 'Front side';

  @override
  String get cameraGuideBack => 'Back side';

  @override
  String get cameraGuidePassport => 'Passport data page';

  @override
  String cameraGuideDocument(int n) {
    return 'Page $n · hold the phone flat over the page';
  }

  @override
  String get cameraDone => 'Done';

  @override
  String get cameraPermissionTitle => 'Camera access needed';

  @override
  String get cameraPermissionBody =>
      'Flash Dox needs the camera to scan documents. You can allow it in Settings.';

  @override
  String get cameraOpenSettings => 'Open settings';

  @override
  String get cameraImportInstead => 'Import instead';

  @override
  String get adjustTitle => 'Adjust edges';

  @override
  String get adjustHint => 'Drag the corners to fit the document';

  @override
  String get adjustAuto => 'Auto';

  @override
  String get adjustRotateLeft => 'Left';

  @override
  String get adjustRotateRight => 'Right';

  @override
  String get adjustRetake => 'Retake';

  @override
  String get adjustDeletePage => 'Delete';

  @override
  String get adjustFindingEdges => 'Finding edges…';

  @override
  String get adjustNext => 'Next';

  @override
  String get pageImageMissing => 'Image missing';

  @override
  String get updateSoftTitle => 'New update available';

  @override
  String get updateSoftBody =>
      'A new version of Flash Dox is ready, with fixes and improvements. It downloads in the background while you keep working.';

  @override
  String get updateSoftUpdate => 'Update';

  @override
  String get updateSoftLater => 'Later';

  @override
  String get updateDownloaded => 'Update downloaded';

  @override
  String get updateRestart => 'Restart';

  @override
  String adjustCheckCorners(int page) {
    return 'Check the corners on page $page';
  }

  @override
  String get enhanceTitle => 'Enhance';

  @override
  String get enhanceBrightness => 'Brightness';

  @override
  String get enhanceContrast => 'Contrast';

  @override
  String enhanceAppliedAll(int n) {
    return 'Applied to all $n pages';
  }

  @override
  String get enhanceHoldToCompare => 'Hold to compare';

  @override
  String get enhanceCompare => 'Compare';

  @override
  String get enhanceAllPagesShort => 'All pages';

  @override
  String get fingersFound => 'Fingers found';

  @override
  String get fingersRemove => 'Remove';

  @override
  String get fingersRemoved => 'Fingers removed';

  @override
  String get enhanceDone => 'Done';

  @override
  String get enhanceReset => 'Reset';

  @override
  String get enhancePenMarks => 'Remove pen marks';

  @override
  String get enhancePenMarksHint => 'Blue and red pen. Printed text stays.';

  @override
  String get enhanceEnhancing => 'Enhancing…';

  @override
  String get filterOriginal => 'Original';

  @override
  String get filterAuto => 'Auto';

  @override
  String get filterColorBoost => 'Color boost';

  @override
  String get filterGrayscale => 'Grayscale';

  @override
  String get filterIdColor => 'Card';

  @override
  String get filterBwPrint => 'B&W';

  @override
  String get filterFdMagic => '✦ FD Magic';

  @override
  String get viewerEdit => 'Edit';

  @override
  String get viewerText => 'Text';

  @override
  String get viewerPrint => 'Print';

  @override
  String get viewerWhatsApp => 'WhatsApp';

  @override
  String get viewerShare => 'Share';

  @override
  String get viewerAddPages => 'Add pages';

  @override
  String get viewerRename => 'Rename';

  @override
  String get viewerReorder => 'Reorder pages';

  @override
  String get viewerDelete => 'Delete document';

  @override
  String get viewerDeletePage => 'Delete page';

  @override
  String viewerPageOf(int n, int total) {
    return '$n of $total';
  }

  @override
  String get viewerUntitled => 'Untitled';

  @override
  String get renameTitle => 'Rename document';

  @override
  String get renameHint => 'Document name';

  @override
  String get deleteDocTitle => 'Delete this document?';

  @override
  String get deleteDocBody =>
      'All pages will be removed from your phone. This can\'t be undone.';

  @override
  String get deletePageTitle => 'Delete this page?';

  @override
  String get deletePageBody => 'The page will be removed from the document.';

  @override
  String get ocrTitle => 'Extracted text';

  @override
  String get ocrThisPage => 'This page';

  @override
  String get ocrAllPages => 'All pages';

  @override
  String get ocrEdit => 'Edit';

  @override
  String get ocrCopyAll => 'Copy all';

  @override
  String get ocrShareTxt => 'Share .txt';

  @override
  String get ocrCopied => 'Text copied';

  @override
  String get ocrEmpty => 'No text found on this page';

  @override
  String get ocrWorking => 'Reading text…';

  @override
  String ocrPageSeparator(int n) {
    return '--- Page $n ---';
  }

  @override
  String get shareTitle => 'Share';

  @override
  String get shareFormat => 'Format';

  @override
  String get sharePdf => 'PDF';

  @override
  String get shareJpg => 'JPG';

  @override
  String get sharePng => 'PNG';

  @override
  String get shareQuality => 'Quality';

  @override
  String get shareQualityStandard => 'Standard';

  @override
  String get shareQualityHigh => 'Best for printing';

  @override
  String get shareQualitySmall => 'Smaller file';

  @override
  String get shareSummaryStandard => 'Standard quality';

  @override
  String get shareSummaryNoLimit => 'no size limit';

  @override
  String get shareImageType => 'Image type';

  @override
  String get printTips => 'Printing tips';

  @override
  String get printTipsDuplexShort =>
      'Double-sided, flip on long edge, 100% size';

  @override
  String get printTipsShort => 'Print at 100% size';

  @override
  String get printNoCutGuides => 'No cut guides';

  @override
  String get printSwapped => 'Front & back swapped';

  @override
  String get printCutGuidesHint => 'Thin marks to cut the cards out';

  @override
  String get printSwapHint =>
      'Use this if the back prints behind the wrong card.';

  @override
  String get printSwap => 'Swap';

  @override
  String get printCopies => 'Copies per sheet';

  @override
  String get photoCutLinesHint => 'Dashed lines to cut the photos out';

  @override
  String get sharePageSize => 'Page size';

  @override
  String get sharePageAuto => 'Auto';

  @override
  String get sharePageA4 => 'A4';

  @override
  String get sharePageLetter => 'Letter';

  @override
  String get sharePageFit => 'Same as scan';

  @override
  String get sharePageFitHint => 'Page is the shape of your scan, no margins';

  @override
  String get sharePageAutoRecommended => 'Auto (recommended)';

  @override
  String get shareMoreOptions => 'More options';

  @override
  String get shareFooter => 'Flash Dox footer';

  @override
  String get settingsFooter => 'Add Flash Dox footer to pages';

  @override
  String get shareImages => 'Images';

  @override
  String shareQualityPerPage(String size) {
    return '~$size per page';
  }

  @override
  String get shareFileName => 'File name';

  @override
  String get shareButton => 'Share';

  @override
  String get shareSaveToPhone => 'Save to phone';

  @override
  String get shareSaved => 'Saved to phone';

  @override
  String get sharePreparing => 'Preparing…';

  @override
  String get pagePreparing => 'Preparing…';

  @override
  String get enhanceFacePicked => 'Card filter picked – photo on page';

  @override
  String get enhanceCardShapePicked => 'Card filter picked – card shape';

  @override
  String get detectTestTitle => 'Detection test';

  @override
  String get detectTestBody =>
      'Each import or scan saves the photo and the corners found to Pictures/Flash Dox/Test, and the detection line to Download/Flash Dox/Test. These are often private papers: turn it off when you are done.';

  @override
  String get detectTestSwitch => 'Save detection test files';

  @override
  String get liveFrameSwitch => 'Save live frame';

  @override
  String get saveOriginalsSwitch => 'Save original photos';

  @override
  String get saveOriginalsSwitchBody =>
      'Every camera photo, exactly as taken, also goes to Pictures/Flash Dox/fd_originals.';

  @override
  String get liveFrameSwitchBody =>
      'While the camera is open, saves what the page outline sees (one picture every 2 s, up to 5) to Pictures/Flash Dox/fd_train.';

  @override
  String get shareWatchVideo => 'Video';

  @override
  String get printTitle => 'Print layout';

  @override
  String get printOutput => 'Output';

  @override
  String get printOutputImage => 'Image';

  @override
  String get printOutputDoubleSided => 'PDF\ndouble-sided';

  @override
  String get printOutputOnePage => 'PDF\none page';

  @override
  String get printActualSize =>
      'Print at 100% / Actual size, flip on long edge.';

  @override
  String get printShare => 'Share';

  @override
  String get printSave => 'Save';

  @override
  String get printNotAvailable => 'Not available for this document';

  @override
  String get unlockTitle => 'Unlock with a short video';

  @override
  String unlockBody(String feature) {
    return 'Watch one video to unlock $feature for this export.';
  }

  @override
  String get unlockWatch => 'Watch video';

  @override
  String get unlockNotNow => 'Not now';

  @override
  String get unlockOffline =>
      'Needs internet for the video. Free options still work.';

  @override
  String get unlockLoading => 'Loading video…';

  @override
  String get featureHighQuality => 'High quality';

  @override
  String get featurePng => 'PNG export';

  @override
  String get featureAllPagesText => 'All pages';

  @override
  String get featureMoreCopies => 'More copies';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsScan => 'Scanning';

  @override
  String get settingsDefaultFilter => 'Default filter';

  @override
  String get settingsShare => 'Sharing';

  @override
  String get settingsDefaultFormat => 'Default format';

  @override
  String get settingsDefaultPageSize => 'PDF page size';

  @override
  String get settingsStorage => 'Storage';

  @override
  String get settingsStorageUsed => 'Used by Flash Dox';

  @override
  String get settingsClearTemp => 'Clear temporary files';

  @override
  String get settingsClearedTemp => 'Temporary files cleared';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsPrivacy => 'Privacy Policy';

  @override
  String get settingsFaq => 'FAQ';

  @override
  String get settingsRate => 'Rate Flash Dox';

  @override
  String get settingsShareApp => 'Share the app';

  @override
  String settingsVersion(String v) {
    return 'Flash Dox · version $v';
  }

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonUndo => 'Undo';

  @override
  String homeSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get homeSelectAll => 'Select all';

  @override
  String homeDeleteManyTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count documents?',
      one: 'Delete 1 document?',
    );
    return '$_temp0';
  }

  @override
  String get homeDeleteManyBody => 'This can\'t be undone from the app.';

  @override
  String homeDeletedMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documents deleted',
      one: '1 document deleted',
    );
    return '$_temp0';
  }

  @override
  String get commonSave => 'Save';

  @override
  String get commonDone => 'Done';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonOk => 'OK';

  @override
  String get commonBack => 'Back';

  @override
  String get commonClose => 'Close';

  @override
  String get commonSelectAll => 'Select all';

  @override
  String get commonCopy => 'Copy';

  @override
  String get errorGeneric => 'Something went wrong';

  @override
  String get errorStorage => 'Couldn\'t write to storage';

  @override
  String get errorImage => 'Couldn\'t process the image';

  @override
  String get errorOcr => 'Couldn\'t read text from the image';

  @override
  String get errorPdf => 'Couldn\'t build the PDF';

  @override
  String get errorPermission => 'Permission needed';

  @override
  String get errorOffline => 'No internet connection';

  @override
  String get splashTagline => 'Scan. Clean. Share.';

  @override
  String get homeHeadline => 'What are we scanning today?';

  @override
  String get homeDocument => 'Docs';

  @override
  String get homeSortLatest => 'Latest';

  @override
  String get homeSortOldest => 'Oldest';

  @override
  String get homeSortName => 'Name';

  @override
  String get homeSortBy => 'Sort documents';

  @override
  String get homeNoResults => 'No documents match your search';

  @override
  String get commonMore => 'More options';

  @override
  String get cameraFlashOnShort => 'On';

  @override
  String get cameraFlashOffShort => 'Off';

  @override
  String get cameraTakePhoto => 'Take photo';

  @override
  String cameraReview(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Review $count pages',
      one: 'Review 1 page',
    );
    return '$_temp0';
  }

  @override
  String get cameraRemoveLast => 'Remove last capture';

  @override
  String pageOfTotal(int n, int total) {
    return 'Page $n of $total';
  }

  @override
  String viewerCounter(int n, int total) {
    return '$n / $total';
  }

  @override
  String get viewerHoldToReorder => 'Hold to reorder';

  @override
  String dateTodayAt(String time) {
    return 'Today, $time';
  }

  @override
  String dateYesterdayAt(String time) {
    return 'Yesterday, $time';
  }

  @override
  String get ocrHint =>
      'Read on your phone · works offline · you can edit before copying';

  @override
  String get ocrTxt => '.txt';

  @override
  String get ocrPrevPage => 'Previous page';

  @override
  String get ocrNextPage => 'Next page';

  @override
  String get shareOneFile => '1 file';

  @override
  String shareImagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return '$_temp0';
  }

  @override
  String get shareQualityStandardHint => 'Smaller file · for sharing';

  @override
  String get shareQualityHighHint => 'Best for printing';

  @override
  String shareButtonFormat(String format) {
    return 'Share $format';
  }

  @override
  String printSheetCaption(String w, String h) {
    return 'A4 · cards at real size, $w × $h mm';
  }

  @override
  String printTipDuplex(String flip, String scale) {
    return 'Print double-sided, $flip, at $scale. Each back lands behind its front.';
  }

  @override
  String printTipSingle(String scale) {
    return 'Print at $scale so cards come out at their real size.';
  }

  @override
  String get printTipFlip => 'flip on long edge';

  @override
  String get printTipScale => '100% / Actual size';

  @override
  String get printShareImage => 'Share image';

  @override
  String unlockFeatureTitle(String feature) {
    return 'Unlock $feature';
  }

  @override
  String get unlockBodyHighQuality =>
      'Watch a short video to export this file at full resolution.';

  @override
  String get unlockBodyPng =>
      'Watch a short video to export lossless PNG images.';

  @override
  String get unlockBodyAllPagesText =>
      'Watch a short video to read the text of every page at once.';

  @override
  String get unlockBodyMoreCopies =>
      'Watch a short video to fit more copies on one sheet.';

  @override
  String get unlockFreeNote =>
      'Scanning, editing and standard sharing always stay free.';

  @override
  String get unlockNeedsInternet => 'Needs internet for the video';

  @override
  String get settingsChoose => 'Choose';

  @override
  String get addFromCamera => 'Camera';

  @override
  String get backLeaveTitle => 'Leave Flash Dox?';

  @override
  String get backLeave => 'Leave';

  @override
  String get backStay => 'Stay';

  @override
  String discardScanTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Discard $count scans?',
      one: 'Discard 1 scan?',
    );
    return '$_temp0';
  }

  @override
  String get discardScan => 'Discard';

  @override
  String get keepEditing => 'Keep editing';

  @override
  String homeDraftTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You have $count unsaved pages',
      one: 'You have 1 unsaved page',
    );
    return '$_temp0';
  }

  @override
  String get homeDraftContinue => 'Continue';

  @override
  String get homeLoading => 'Loading your documents';

  @override
  String get homeDraftSubtitle => 'Pick up where you left off';

  @override
  String keepPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Keep your $count pages?',
      one: 'Keep your page?',
    );
    return '$_temp0';
  }

  @override
  String get keepPagesSave => 'Save as document';

  @override
  String get signRotate => 'Rotate';

  @override
  String get keepPagesSaved => 'Saved as a document. Open it from Home.';

  @override
  String get adjustEdgesNotFound =>
      'Couldn\'t find the edges — drag the corners';

  @override
  String get settingsShutterSound => 'Shutter sound';

  @override
  String get settingsAutoRotate => 'Auto-rotate pages';

  @override
  String get settingsDefaultQuality => 'Default quality';

  @override
  String get printCutGuides => 'Cut guides';

  @override
  String get printSwapSides => 'Swap front & back';

  @override
  String printSheetTitleFronts(int n, int total) {
    return 'Sheet $n of $total · Fronts · print first';
  }

  @override
  String printSheetTitleBacks(int n, int total, int front) {
    return 'Sheet $n of $total · Backs · print on the back of sheet $front';
  }

  @override
  String printSheetOf(int n, int total) {
    return 'Sheet $n of $total';
  }

  @override
  String get shareLayout => 'Layout';

  @override
  String get shareLayoutOneImage => 'One image (front + back)';

  @override
  String get shareLayoutSeparate => 'Separate images';

  @override
  String get defaultDocName => 'FD Scanner';

  @override
  String get cameraRetake => 'Retake';

  @override
  String get cameraDark => 'It\'s dark — turn on the flash for a sharper scan.';

  @override
  String get cameraUnreadable =>
      'That photo couldn\'t be read. Please take it again.';

  @override
  String get cameraStorageLow =>
      'Your phone storage is almost full — scans may be slow.';

  @override
  String get cameraStorageFull =>
      'Not enough storage to save scans. Free up space and try again.';

  @override
  String get saveStorageLow =>
      'Your phone is almost full. Flash Dox may not be able to save new scans.';

  @override
  String cameraPreparingProgress(int done, int total) {
    return 'Preparing $done of $total…';
  }

  @override
  String get settingsMagneticEdges => 'Magnetic edges';

  @override
  String get cameraStarting => 'Starting camera…';

  @override
  String get cameraNotStarted => 'Camera didn\'t start · Tap to retry';

  @override
  String get cameraHintDocument => 'Hold the phone flat over the page';

  @override
  String get cameraHoldStill => 'Hold still…';

  @override
  String get cameraLowLight => 'Low light: turn on flash';

  @override
  String get adjustBlurry => 'Photo looks blurry';

  @override
  String get cameraHintCard => 'Fit the card in the frame';

  @override
  String get enhanceAdjust => 'Adjust';

  @override
  String get enhanceEdges => 'Edges';

  @override
  String get enhanceCrop => 'Crop';

  @override
  String get enhanceApplyAll => 'Apply to all';

  @override
  String enhanceOnThisPage(String filter) {
    return '$filter on this page';
  }

  @override
  String enhanceApplyAllN(int n) {
    return 'Apply to all $n';
  }

  @override
  String get enhanceZoomIn => 'Zoom in';

  @override
  String get enhanceZoomOut => 'Zoom out';

  @override
  String sharePageFailed(int page) {
    return 'Page $page couldn\'t be enhanced';
  }

  @override
  String get sharePageFailedBody =>
      'Try again, or use this page without its filter.';

  @override
  String get sharePageWithoutFilter => 'Use without filter';

  @override
  String sharePreparingPages(int done, int total) {
    return 'Enhancing page $done of $total…';
  }

  @override
  String get homeTools => 'Tools';

  @override
  String get toolPassportPhoto => 'Passport photo';

  @override
  String get toolSign => 'Sign document';

  @override
  String get toolShrinkPdf => 'Shrink PDF';

  @override
  String get toolExtractText => 'Extract text';

  @override
  String get pickDocumentEmpty => 'No documents yet. Scan one first.';

  @override
  String get shareMaxSize => 'Max file size';

  @override
  String get shareMaxSizeHint => 'For upload limits on forms and portals';

  @override
  String get maxSizeNoLimit => 'No limit';

  @override
  String maxSizeUnder(String size) {
    return 'Under $size';
  }

  @override
  String get maxSizeBody =>
      'The PDF is shrunk until it fits. Use this when a form or portal limits the upload size.';

  @override
  String get maxSizeNoteOriginal => 'Original size';

  @override
  String get maxSizeNote1mb => 'Email and most portals';

  @override
  String get maxSizeNote500kb => 'Common form limit';

  @override
  String get maxSizeNote200kb => 'Small text may get soft';

  @override
  String get maxSizeTagBest => 'Best';

  @override
  String get maxSizeTagSharp => 'Sharp';

  @override
  String get maxSizeTagGood => 'Good';

  @override
  String get maxSizeTagReadable => 'Readable';

  @override
  String get maxSizeCustom => 'Custom';

  @override
  String get maxSizeCustomHint => 'e.g. 300';

  @override
  String get maxSizeKb => 'KB';

  @override
  String shareReadySize(String size) {
    return 'Ready · $size';
  }

  @override
  String get shareHardToRead => 'Small text may be hard to read.';

  @override
  String get shareNeedsGrayscale =>
      'Can\'t fit in colour. Make it black and white to fit?';

  @override
  String get shareMakeGrayscale => 'Black and white';

  @override
  String shareCantFit(String size) {
    return 'Can\'t get under $size without making it unreadable. Try fewer pages or black and white.';
  }

  @override
  String get shareShrinking => 'Making it fit…';

  @override
  String get folderAll => 'All';

  @override
  String get folderBills => 'Bills';

  @override
  String get folderIds => 'IDs';

  @override
  String get folderEducation => 'Education';

  @override
  String get folderReceipts => 'Receipts';

  @override
  String get folderPhotos => 'Photos';

  @override
  String get viewerInsertAfter => 'Insert after this page';

  @override
  String get viewerMove => 'Move';

  @override
  String get testPanelTitle => 'Test build';

  @override
  String get testWriteLogs => 'Write logs';

  @override
  String get testWriteLogsBody =>
      'Off by default. Turn on before testing, then share the log below.';

  @override
  String get testLiveOutline => 'Live outline';

  @override
  String get testBentPages => 'Bent-page flattening';

  @override
  String get testFingers => 'Finger detection';

  @override
  String get testGrain => 'Grain cleaner';

  @override
  String get testFailPage2 => 'Make page 2 fail (Share)';

  @override
  String get testSharePerfLog => 'Share performance log';

  @override
  String get testClearPerfLog => 'Clear performance log';

  @override
  String get testRunTitle => 'Scan timing';

  @override
  String get testRunCopy => 'Copy times';

  @override
  String get testRunCopied => 'Times copied';

  @override
  String get testRunShare => 'Share full log';

  @override
  String get testCopyLastRun => 'Copy last scan times';

  @override
  String get testShareCrashLog => 'Share crash log';

  @override
  String savedTo(String folder) {
    return 'Saved to $folder';
  }

  @override
  String get saveOpen => 'Open';

  @override
  String get saveNeedsStorageTitle => 'Allow saving to your phone';

  @override
  String get saveNeedsStorageBody =>
      'Flash Dox needs storage access to put the file in your Pictures or Download folder.';

  @override
  String get viewerDeleteWholeTitle => 'Delete the whole document?';

  @override
  String viewerPageDeleted(int number) {
    return 'Page $number deleted';
  }

  @override
  String get backPressAgain => 'Press back again to exit';

  @override
  String get homeScanTitle => 'Scan a document';

  @override
  String get homeScanSubtitle => 'Auto crop · PDF in seconds';

  @override
  String get homeRecent => 'Recent';

  @override
  String get homeDeselectAll => 'Deselect all';

  @override
  String homeResultsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '1 result',
      zero: 'No results',
    );
    return '$_temp0';
  }

  @override
  String get toolReduceSize => 'Reduce size';

  @override
  String get cameraSettings => 'Camera settings';

  @override
  String get reduceTitle => 'Reduce size';

  @override
  String get reducePickTitle => 'Make a PDF or photos smaller';

  @override
  String get reduceChoosePdf => 'Choose PDF';

  @override
  String get reduceChooseImages => 'Choose images';

  @override
  String get reduceMaxSize => 'Max file size';

  @override
  String get reduceMaxSizeEach => 'Max file size, each image';

  @override
  String get reduceCustom => 'Custom';

  @override
  String get reduceCustomKbTitle => 'Max file size in KB';

  @override
  String get reducePixels => 'Size in pixels';

  @override
  String get reduceOriginal => 'Original';

  @override
  String reduceLongSide(int px) {
    return '$px px long side';
  }

  @override
  String get reduceWidth => 'Width';

  @override
  String get reduceHeight => 'Height';

  @override
  String get reduceKeepShape => 'Keep the shape';

  @override
  String get reduceFormat => 'Format';

  @override
  String get reduceGo => 'Reduce';

  @override
  String get reduceWorking => 'Reducing…';

  @override
  String reduceBeforeAfter(String before, String after) {
    return '$before → $after';
  }

  @override
  String reducePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String reduceImages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return '$_temp0';
  }

  @override
  String reduceSmallest(String size) {
    return 'Smallest possible: $size';
  }

  @override
  String get reduceSaveAnyway => 'Make it anyway';

  @override
  String get reduceSmallestHint =>
      'This is the smallest at this size. For smaller, choose fewer pixels.';

  @override
  String get reduceDone => 'Done!';

  @override
  String reduceSmaller(int percent) {
    return '$percent% smaller';
  }

  @override
  String get reduceAnother => 'Reduce another file';

  @override
  String get reducePdfWarningTitle => 'Text won\'t be selectable';

  @override
  String get reducePdfWarningBody =>
      'Reducing turns each page into an image. Text in this PDF won\'t be selectable afterwards.';

  @override
  String get reduceContinue => 'Continue';

  @override
  String get reduceOriginalKept => 'The original file is not changed.';

  @override
  String get cameraAutoCapture => 'Auto capture';

  @override
  String get cameraAutoCaptureHint =>
      'Takes the photo when the page is found and the phone is still';

  @override
  String get cameraHdPhotos => 'HD photos';

  @override
  String get cameraHdPhotosHint =>
      'Up to 16 MP, for small print. Bigger files.';

  @override
  String get cameraTiltGuide => 'Tilt guide';

  @override
  String get cameraTiltGuideHint =>
      'Tells you when the phone isn\'t flat over the page';

  @override
  String get cameraGrid => 'Grid';

  @override
  String get cameraGridHint => 'Lines to help line up the page';

  @override
  String get cameraShutterSound => 'Shutter sound';

  @override
  String get cameraShutterSoundHint => 'A click when the photo is taken';

  @override
  String get cameraAutoCrop => 'Auto crop';

  @override
  String get cameraAutoCropHint =>
      'Off: Adjust edges starts with the whole photo';

  @override
  String get cameraUndo => 'Undo';

  @override
  String get cameraPhotoNotSaved => 'Photo not saved — tap the shutter again';

  @override
  String cameraPageRemoved(int number) {
    return 'Page $number removed';
  }

  @override
  String get cameraPageFound => 'Page found · hold still';

  @override
  String get cameraHoldFlat => 'Hold the phone flat';

  @override
  String get cameraPointAtPage => 'Point at a page';

  @override
  String get cameraHdSlow =>
      'HD uses more memory and may be slow on this phone.';

  @override
  String get cameraAutoShort => 'A';

  @override
  String get cameraHdShort => 'HD';

  @override
  String get dateToday => 'Today';

  @override
  String get dateYesterday => 'Yesterday';

  @override
  String get sharePages => 'Pages';

  @override
  String get sharePagesHint => 'Share all pages or just some';

  @override
  String sharePagesAll(int count) {
    return 'All ($count)';
  }

  @override
  String sharePagesSome(int count, int total) {
    return '$count of $total';
  }

  @override
  String pagePickerSelected(int count, int total) {
    return '$count of $total selected';
  }

  @override
  String get pagePickerNone => 'None';

  @override
  String get viewerMovePagesTo => 'Move pages to';

  @override
  String get viewerMoveNewDocument => 'New document';

  @override
  String viewerPagesMoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages moved',
      one: '1 page moved',
    );
    return '$_temp0';
  }

  @override
  String viewerDeletePagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count pages?',
      one: 'Delete 1 page?',
    );
    return '$_temp0';
  }

  @override
  String get viewerDeletePagesBody => 'They will be removed from the document.';

  @override
  String get folderOther => 'Other';

  @override
  String folderEmpty(String folder) {
    return 'Nothing in $folder yet';
  }

  @override
  String smartLooksLike(String kind) {
    return 'Looks like $kind';
  }

  @override
  String smartRenameTo(String title, String folder) {
    return 'Rename to “$title” · $folder';
  }

  @override
  String get smartApply => 'Apply';

  @override
  String get smartDismiss => 'Dismiss suggestion';

  @override
  String get menuMoveToFolder => 'Move to folder';

  @override
  String movedToFolder(String folder) {
    return 'Moved to $folder';
  }

  @override
  String sidesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sides',
      one: '1 side',
    );
    return '$_temp0';
  }

  @override
  String get activitySigned => 'Signed';

  @override
  String get viewerSign => 'Sign';

  @override
  String get signTitle => 'Sign document';

  @override
  String get signHint => 'Drag to move · drag the corner to resize';

  @override
  String get signInk => 'Ink';

  @override
  String get signChange => 'Change';

  @override
  String get signAllPages => 'Sign all pages';

  @override
  String signSignedPages(int count) {
    return 'Signed $count pages';
  }

  @override
  String get signAddDate => 'Add date';

  @override
  String get signAddSignature => 'Add signature';

  @override
  String get signRemove => 'Remove';

  @override
  String get signPrevPage => 'Previous page';

  @override
  String get signNextPage => 'Next page';

  @override
  String get mySignatureTitle => 'My signature';

  @override
  String get mySignatureScan => 'Scan from paper';

  @override
  String get mySignatureDraw => 'Draw';

  @override
  String get mySignatureInk => 'Ink colour';

  @override
  String get inkBlack => 'Black';

  @override
  String get inkBlue => 'Blue';

  @override
  String get inkOriginal => 'Original';

  @override
  String get mySignatureScanTip =>
      'Sign on white paper with a dark pen, then take a photo. Your signature is saved only on this phone.';

  @override
  String get mySignatureDrawTip =>
      'Sign with your finger in the box. Your signature is saved only on this phone.';

  @override
  String get mySignatureTakePhoto => 'Take photo';

  @override
  String get mySignatureRetake => 'Retake';

  @override
  String get mySignatureSave => 'Save signature';

  @override
  String get mySignatureBgRemoved => 'Background removed';

  @override
  String get mySignatureNotFound =>
      'Couldn\'t find a signature. Use white paper and a dark pen, and fill the frame.';

  @override
  String get mySignatureUndo => 'Undo';

  @override
  String get mySignatureClear => 'Clear';

  @override
  String get settingsSignature => 'Signature';

  @override
  String get settingsMySignature => 'My signature';

  @override
  String get settingsSignatureSaved => 'Saved';

  @override
  String get settingsSignatureNone => 'Not set';

  @override
  String get settingsSignatureDelete => 'Delete signature';

  @override
  String get settingsSignatureDeleteBody =>
      'Pages you already signed keep their signature.';

  @override
  String get modePhoto => 'Passport photo';

  @override
  String get photoSheetType => 'Photo sheet';

  @override
  String get activityPhotoSheet => 'Photo sheet';

  @override
  String get photoTitle => 'Passport photo';

  @override
  String get photoSize35x45 => '35 × 45 mm';

  @override
  String get photoSize2x2 => '2 × 2 in';

  @override
  String get photoSizeCustom => 'Custom';

  @override
  String get photoCustomTitle => 'Photo size';

  @override
  String get photoWidthMm => 'Width (mm)';

  @override
  String get photoHeightMm => 'Height (mm)';

  @override
  String get photoHint => 'Pinch to zoom · fit the face in the oval';

  @override
  String get photoTopOfHead => 'Top of head';

  @override
  String get photoChin => 'Chin';

  @override
  String get photoTakePhoto => 'Take a photo';

  @override
  String get photoFromGallery => 'Choose from gallery';

  @override
  String get photoSheetTitle => 'Print sheet';

  @override
  String get photoSheetPdfHint => 'To print, exact size';

  @override
  String get photoSheetJpgHint => 'Photo shop · WhatsApp';

  @override
  String get photoPaperA4 => 'A4';

  @override
  String get photoPaper4x6 => '4 × 6 in photo paper';

  @override
  String get photoCopies => 'Photos on sheet';

  @override
  String get photoCutLines => 'Cut lines';

  @override
  String get photoPrintTip =>
      'Print at 100% / Actual size. Photo shops can print the 4 × 6 sheet on glossy photo paper.';

  @override
  String get photoSharePdf => 'Share PDF';

  @override
  String get photoModeSheet => 'Print sheet';

  @override
  String get photoModeSingle => 'Single photo';

  @override
  String get photoSingleCaption => 'One photo to send or upload';

  @override
  String photoDefaultTitle(String date) {
    return 'Passport photo – $date';
  }

  @override
  String get photoStepCrop => 'Step 1 of 2 · Crop';

  @override
  String photoStepSheet(String size) {
    return 'Step 2 of 2 · $size';
  }

  @override
  String get photoSizeLabel => 'Photo size';

  @override
  String get photoRetake => 'Retake';

  @override
  String get photoEnhanceLabel => 'Enhance';

  @override
  String get photoEnhanceOff => 'Original';

  @override
  String get photoEnhanceNatural => 'Natural';

  @override
  String get photoEnhanceOffHint => 'The photo as taken.';

  @override
  String get photoEnhanceNaturalHint =>
      'Fixes the colour of the light and the brightness. The face is never retouched.';

  @override
  String get photoNotSeparated =>
      'Couldn\'t separate the background. Try a plain wall and even light.';

  @override
  String get photoPreview => 'Preview';

  @override
  String photoUpTo(int count) {
    return 'Up to $count photos';
  }

  @override
  String photoSheetCaption(String paper, int count) {
    return '$paper · $count photos at real size · dashed = cut lines';
  }

  @override
  String get photoPaperLabel => 'Paper';

  @override
  String get homeIdCard => 'ID Card';

  @override
  String get folderOffice => 'Office';

  @override
  String get cameraHintPassport => 'Fit the open data page in the frame';

  @override
  String get cameraHintPassportPhoto =>
      'Plain wall behind · face the camera · even light';

  @override
  String get cameraHintSignature => 'Sign on white paper · fill the frame';

  @override
  String get cameraHintExtractText => 'Hold flat · text should fill the frame';

  @override
  String get photoLoadFailed => 'Couldn\'t open this photo. Take it again.';

  @override
  String printImageCaption(String w, String h) {
    return 'Image $w × $h mm · cards at real size';
  }

  @override
  String get pickTitleSign => 'Pick a document to sign, or scan a new one';

  @override
  String get pickTitleShrink => 'Pick a document to shrink, or scan a new one';

  @override
  String get pickTitleText =>
      'Pick a document to read text from, or scan a new one';

  @override
  String get pickScanNew => 'Scan new';

  @override
  String get pickFromPhotos => 'From photos';

  @override
  String get pickOrDocument => 'Or pick a document';

  @override
  String get mySignatureSignHere => 'Sign here';

  @override
  String get mySignatureTapToSign => 'Tap to sign';

  @override
  String get cameraFlip => 'Switch camera';

  @override
  String get cameraTimerOn => '3 second timer on';

  @override
  String get cameraTimerOff => '3 second timer off';

  @override
  String get maxSizeNotePhoto200kb => 'Most online forms';

  @override
  String get maxSizeNotePhoto100kb => 'Common photo limit';

  @override
  String get maxSizeNotePhoto50kb => 'Strict upload limits';

  @override
  String sharePhotoCantFit(String size) {
    return 'Can\'t get the photo under $size and keep it clear. Try a bigger limit.';
  }

  @override
  String get photoBackgroundLabel => 'Background';

  @override
  String get photoBackgroundOriginal => 'Original';

  @override
  String get photoBackgroundWhite => 'White';

  @override
  String get photoBackgroundOffWhite => 'Off-white';

  @override
  String get photoBackgroundLightBlue => 'Light blue';

  @override
  String get photoBackgroundSkyBlue => 'Sky blue';

  @override
  String get shareImageSize => 'Image size';

  @override
  String get shareImageSizeHint => 'Exact pixels for online forms';

  @override
  String get imageSizeFull => 'Full resolution';

  @override
  String imageSizePrint(int w, int h) {
    return 'Print size (300 DPI) · $w × $h px';
  }

  @override
  String imageSizePx(int w, int h) {
    return '$w × $h px';
  }

  @override
  String get imageSizeCustom => 'Custom';

  @override
  String get imageSizeWidth => 'Width (px)';

  @override
  String get imageSizeHeight => 'Height (px)';

  @override
  String get photoBackgroundDarkBlue => 'Dark blue';

  @override
  String get pdfErrDamaged => 'This PDF can\'t be opened. It may be damaged.';

  @override
  String get pdfErrPassword => 'Wrong password. Try again.';

  @override
  String get pdfErrNotPdf => 'This file isn\'t a PDF.';

  @override
  String get pdfErrNoSpace => 'Not enough space on your phone to save this.';

  @override
  String get pdfErrTooLarge => 'This PDF is too large for this phone.';

  @override
  String get pdfErrNotLocked => 'This PDF isn\'t locked with a password.';

  @override
  String get pdfStopTitle => 'Stop and discard?';

  @override
  String get pdfStopBody =>
      'The file being made will be deleted. The original stays as it is.';

  @override
  String get pdfStop => 'Stop';

  @override
  String get pdfKeepGoing => 'Keep going';

  @override
  String pdfProgressMerging(int done, int total) {
    return 'Merging… page $done of $total';
  }

  @override
  String pdfProgressSplitting(int done, int total) {
    return 'Splitting… page $done of $total';
  }

  @override
  String pdfProgressSaving(int done, int total) {
    return 'Saving… page $done of $total';
  }

  @override
  String pdfProgressReading(int done, int total) {
    return 'Reading page $done of $total';
  }

  @override
  String pdfProgressConverting(int done, int total) {
    return 'Converting… page $done of $total';
  }

  @override
  String pdfProgressSigning(int done, int total) {
    return 'Signing… page $done of $total';
  }

  @override
  String get pdfProgressWorking => 'Working…';

  @override
  String get pdfProgressOpening => 'Opening…';

  @override
  String get pdfLockedTitle => 'This PDF is locked';

  @override
  String get pdfLockedBody => 'Type its password to open it.';

  @override
  String get pdfPasswordHint => 'Password';

  @override
  String get pdfConfirmPasswordHint => 'Confirm password';

  @override
  String get pdfShowPassword => 'Show password';

  @override
  String get pdfHidePassword => 'Hide password';

  @override
  String get pdfOpen => 'Open';

  @override
  String get pdfPasswordsDontMatch => 'Passwords don\'t match';

  @override
  String get pdfPasswordTooShort => 'Use at least 4 characters';

  @override
  String get pdfPasswordNote =>
      'Keep it safe: a forgotten password can\'t be recovered.';

  @override
  String get pdfAddPasswordTitle => 'Add password';

  @override
  String get pdfAddPasswordBody =>
      'Anyone opening the new file will need this password.';

  @override
  String get pdfRemovePasswordTitle => 'Remove password';

  @override
  String get pdfRemovePasswordBody =>
      'Type the current password. An unlocked copy is saved; the original keeps its password.';

  @override
  String get pdfSuffixLocked => 'Locked';

  @override
  String get pdfSuffixUnlocked => 'Unlocked';

  @override
  String get pdfSuffixSigned => 'Signed';

  @override
  String get pdfSuffixEdited => 'Edited';

  @override
  String get pdfSuffixSplit => 'Split';

  @override
  String get pdfSuffixMerged => 'Merged';

  @override
  String get pdfSuffixReduced => 'Reduced';

  @override
  String pdfPagesAndSize(int pages, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      pages,
      locale: localeName,
      other: '$pages pages',
      one: '1 page',
    );
    return '$_temp0 · $size';
  }

  @override
  String pdfPageCount(int pages) {
    String _temp0 = intl.Intl.pluralLogic(
      pages,
      locale: localeName,
      other: '$pages pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String pdfPageCounter(int page, int total) {
    return '$page / $total';
  }

  @override
  String get pdfToolPages => 'Pages';

  @override
  String get pdfToolSign => 'Sign';

  @override
  String get pdfToolTools => 'Tools';

  @override
  String get pdfSaveCopy => 'Save as copy';

  @override
  String get pdfSaved => 'Saved';

  @override
  String get pdfSavedSnack => 'Saved to Flash Dox';

  @override
  String get pdfSavedView => 'View';

  @override
  String get pdfSaving => 'Saving…';

  @override
  String get pdfFileInfo => 'File info';

  @override
  String get pdfInfoName => 'Name';

  @override
  String get pdfInfoPages => 'Pages';

  @override
  String get pdfInfoSize => 'Size';

  @override
  String get pdfInfoPassword => 'Password';

  @override
  String get pdfInfoYes => 'Yes';

  @override
  String get pdfInfoNo => 'No';

  @override
  String get pdfInfoAdded => 'Added';

  @override
  String get pdfMetaImported => 'Imported PDF';

  @override
  String get pdfMetaMerged => 'Merged PDF';

  @override
  String get pdfMetaSplit => 'Split PDF';

  @override
  String get pdfMetaPdf => 'PDF';

  @override
  String get pdfMetaLocked => 'Locked';

  @override
  String get pdfToolsTitle => 'PDF tools';

  @override
  String get pdfOpenCardTitle => 'Open a PDF';

  @override
  String get pdfOpenCardBody => 'From Downloads, WhatsApp, Drive…';

  @override
  String get pdfSectionOrganise => 'Organise';

  @override
  String get pdfSectionProtect => 'Protect & sign';

  @override
  String get pdfSectionConvert => 'Convert';

  @override
  String get pdfToolMerge => 'Merge PDFs';

  @override
  String get pdfToolSplit => 'Split';

  @override
  String get pdfToolPageManager => 'Pages';

  @override
  String get pdfToolPageSize => 'Page size';

  @override
  String get pdfToolAddPassword => 'Add password';

  @override
  String get pdfToolRemovePassword => 'Remove password';

  @override
  String get pdfToolSignPdf => 'Sign';

  @override
  String get pdfToolToImages => 'PDF to images';

  @override
  String get pdfToolToText => 'PDF to text';

  @override
  String get pdfToolImagesToPdf => 'Images to PDF';

  @override
  String get pdfToolsFooter =>
      'Every tool makes a new file. The original PDF is never changed.';

  @override
  String get pdfChooseTitle => 'Choose a PDF';

  @override
  String get pdfChooseFilesTitle => 'Choose files to merge';

  @override
  String pdfAddFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Add $count files',
      one: 'Add 1 file',
      zero: 'Add files',
    );
    return '$_temp0';
  }

  @override
  String get pdfTabFlashDox => 'Flash Dox';

  @override
  String get pdfTabPhone => 'Phone';

  @override
  String get pdfPhoneBody =>
      'Pick a PDF from Downloads, WhatsApp, Drive or the SD card.';

  @override
  String get pdfPhoneButton => 'Choose from phone';

  @override
  String get pdfNoDocuments => 'No documents yet';

  @override
  String get pdfMakingScanPdf => 'Making the PDF…';

  @override
  String get mergeTitle => 'Merge PDFs';

  @override
  String mergeHeader(int files, int pages) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files files',
      one: '1 file',
    );
    String _temp1 = intl.Intl.pluralLogic(
      pages,
      locale: localeName,
      other: '$pages pages',
      one: '1 page',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get mergeAddPdf => 'Add PDF';

  @override
  String get mergeAddPhotos => 'Add photos';

  @override
  String get mergeFileName => 'New file name';

  @override
  String mergeButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'Merge $_temp0';
  }

  @override
  String get mergeTooFew => 'Add at least 2 files to merge.';

  @override
  String get mergeLimitFiles => 'You can merge up to 30 files at a time.';

  @override
  String get mergeLimitPages => 'You can merge up to 1,000 pages at a time.';

  @override
  String mergeDone(int pages, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      pages,
      locale: localeName,
      other: '$pages pages',
      one: '1 page',
    );
    return 'Merged · $_temp0 · $size';
  }

  @override
  String get mergePhotos => 'Photos';

  @override
  String get mergeRemove => 'Remove';

  @override
  String get mergeEmpty => 'Add PDFs or photos to merge them into one file.';

  @override
  String get splitTitle => 'Split';

  @override
  String get splitModePick => 'Pick pages';

  @override
  String get splitModeEach => 'Every page';

  @override
  String get splitModeEvery => 'Every N pages';

  @override
  String get splitHint => 'Type pages like 1-3, 6';

  @override
  String splitBadPage(int page, int total) {
    return 'Page $page doesn\'t exist ($total pages)';
  }

  @override
  String splitEveryHint(int n, int files) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files files',
      one: '1 file',
    );
    return 'every $n pages → $_temp0';
  }

  @override
  String get splitEachHint => 'Each page becomes its own PDF, in a new folder.';

  @override
  String splitMakePdf(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return 'Make PDF with $_temp0';
  }

  @override
  String splitMakeFiles(int count) {
    return 'Make $count files';
  }

  @override
  String splitDoneFiles(int count, String folder) {
    return '$count files in “$folder”';
  }

  @override
  String get pageSizeTitle => 'Page size';

  @override
  String get pageSizeA4 => 'A4';

  @override
  String get pageSizeLetter => 'Letter';

  @override
  String get pageSizeLegal => 'Legal';

  @override
  String get pageSizeFit => 'Fit each page';

  @override
  String get pageSizeFitHint =>
      'Each page keeps its size; odd crop boxes are removed.';

  @override
  String get pageSizeHint =>
      'Each page is fitted on the new paper with a small margin. Landscape pages stay landscape. Text stays text.';

  @override
  String get pageSizeButton => 'Make PDF';

  @override
  String get pmTitle => 'Pages';

  @override
  String pmHeader(int pages, int selected) {
    String _temp0 = intl.Intl.pluralLogic(
      pages,
      locale: localeName,
      other: '$pages pages',
      one: '1 page',
    );
    return '$_temp0 · $selected selected';
  }

  @override
  String get pmAdd => 'Add pages';

  @override
  String get pmRotate => 'Rotate';

  @override
  String get pmCopy => 'Copy';

  @override
  String get pmSaveImage => 'Save image';

  @override
  String get pmDelete => 'Delete';

  @override
  String pmDeleteConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count pages?',
      one: 'Delete 1 page?',
    );
    return '$_temp0';
  }

  @override
  String pmDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages deleted',
      one: '1 page deleted',
    );
    return '$_temp0';
  }

  @override
  String get pmNeedOne => 'A PDF needs at least 1 page.';

  @override
  String pmImagesSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images saved to Gallery',
      one: '1 image saved to Gallery',
    );
    return '$_temp0';
  }

  @override
  String get pmAddCamera => 'Scan with camera';

  @override
  String get pmAddPhotos => 'Photos';

  @override
  String get pmAddPdf => 'Another PDF';

  @override
  String get pmDiscardTitle => 'Discard changes?';

  @override
  String get pmDiscardBody => 'Your changes to the pages will be lost.';

  @override
  String get pmDiscard => 'Discard';

  @override
  String get pmSelectHint => 'Tap pages to select them. Hold and drag to move.';

  @override
  String get toImagesTitle => 'PDF to images';

  @override
  String get toImagesAll => 'All pages';

  @override
  String get toImagesSome => 'Choose pages';

  @override
  String get toImagesQuality => 'Quality';

  @override
  String get toImagesStandard => 'Standard · 150 dpi';

  @override
  String get toImagesHigh => 'High · 200 dpi';

  @override
  String toImagesButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Make $count images',
      one: 'Make 1 image',
    );
    return '$_temp0';
  }

  @override
  String toImagesDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images saved in Flash Dox',
      one: '1 image saved in Flash Dox',
    );
    return '$_temp0';
  }

  @override
  String get toImagesSaveGallery => 'Save to gallery';

  @override
  String toTextPage(int page) {
    return '— Page $page —';
  }

  @override
  String get toTextEmpty => 'No text found in this PDF.';

  @override
  String get exportPasswordProtect => 'Password protect';

  @override
  String get exportPasswordProtectHint => 'PDF only · asked when opening';

  @override
  String get homeAllTools => 'All tools';

  @override
  String get toolMergePdfs => 'Merge PDFs';

  @override
  String get badgeNew => 'NEW';

  @override
  String get viewerEmail => 'Email';

  @override
  String get shareEmailTooLargeTitle => 'Too large for email';

  @override
  String shareEmailTooLargeBody(String size) {
    return 'This PDF is $size. Most email apps stop at 20–25 MB.';
  }

  @override
  String shareEmailTooLargeBodyImages(String size) {
    return 'These pictures are $size. Most email apps stop at 20–25 MB.';
  }

  @override
  String get shareEmailReduce => 'Reduce and email';

  @override
  String get shareEmailReduceSub => 'A smaller file, text stays readable';

  @override
  String get shareEmailRecommended => 'Recommended';

  @override
  String get shareEmailFullSize => 'Email at full size';

  @override
  String get shareEmailFallback => 'Couldn\'t open email — choose an app';

  @override
  String get settingsFeedback => 'Send feedback';

  @override
  String get settingsFeedbackSub => 'Tell us what to fix or add';

  @override
  String get reportPageProblem => 'Report a problem with this page';

  @override
  String get feedbackAttachPage => 'Attach this page';

  @override
  String get feedbackNoEmail => 'No email app found on this phone';

  @override
  String get testReviewPrompt => 'Show the rating prompt now';

  @override
  String get magicToggle => 'Flash Magic';

  @override
  String get magicDone => 'Magic';

  @override
  String get magicTip =>
      'Flash Magic: crop, straighten and clean every page for you';

  @override
  String get magicCardLine => 'Let AI scan it for you';

  @override
  String get magicStepEdges => 'Finding the page…';

  @override
  String get magicStepStraighten => 'Straightening…';

  @override
  String get magicStepClean => 'Cleaning up…';

  @override
  String get magicStepPdf => 'Making your PDF…';

  @override
  String get magicSlow => 'Large photo, almost done…';

  @override
  String get magicShowNow => 'Show pages now';

  @override
  String magicReady(int i, int n) {
    return '$i of $n ready';
  }

  @override
  String magicCheckNotice(int n) {
    return 'Page $n may need a quick look · tap Edit';
  }

  @override
  String magicSubtitle(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n pages',
      one: '1 page',
    );
    return 'Flash Magic · $_temp0';
  }

  @override
  String get detectTestMagic => 'Flash Magic on this phone';

  @override
  String get detectTestMagicSub =>
      'Skips Remote Config and the rollout (not on low-RAM phones)';

  @override
  String get detectTestLabels => 'Save photos for labelling';

  @override
  String get detectTestLabelsSub =>
      'At Next on Adjust edges: the photo and its final corners to Pictures/Flash Dox/Labels';
}
