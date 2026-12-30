import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox'**
  String get appName;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @navScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get navScan;

  /// No description provided for @homeTitle.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox'**
  String get homeTitle;

  /// No description provided for @homeQuickActions.
  ///
  /// In en, this message translates to:
  /// **'Quick actions'**
  String get homeQuickActions;

  /// No description provided for @homeRecentActivity.
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get homeRecentActivity;

  /// No description provided for @homeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search documents'**
  String get homeSearchHint;

  /// No description provided for @homeEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No scans yet'**
  String get homeEmptyTitle;

  /// No description provided for @homeEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Tap the camera button to scan your first document, or import photos from your gallery.'**
  String get homeEmptyBody;

  /// No description provided for @homeImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get homeImport;

  /// No description provided for @homeImportGallery.
  ///
  /// In en, this message translates to:
  /// **'From gallery'**
  String get homeImportGallery;

  /// No description provided for @homeImportFiles.
  ///
  /// In en, this message translates to:
  /// **'From files'**
  String get homeImportFiles;

  /// No description provided for @modeDocument.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get modeDocument;

  /// No description provided for @modeIdCard.
  ///
  /// In en, this message translates to:
  /// **'ID card'**
  String get modeIdCard;

  /// No description provided for @modePassport.
  ///
  /// In en, this message translates to:
  /// **'Passport'**
  String get modePassport;

  /// No description provided for @activityCreated.
  ///
  /// In en, this message translates to:
  /// **'Scanned'**
  String get activityCreated;

  /// No description provided for @activityEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get activityEdited;

  /// No description provided for @activitySharedPdf.
  ///
  /// In en, this message translates to:
  /// **'Shared as PDF'**
  String get activitySharedPdf;

  /// No description provided for @activitySharedImages.
  ///
  /// In en, this message translates to:
  /// **'Shared as images'**
  String get activitySharedImages;

  /// No description provided for @activitySavedToPhone.
  ///
  /// In en, this message translates to:
  /// **'Saved to phone'**
  String get activitySavedToPhone;

  /// No description provided for @activityTextCopied.
  ///
  /// In en, this message translates to:
  /// **'Text copied'**
  String get activityTextCopied;

  /// No description provided for @activityPrintLayout.
  ///
  /// In en, this message translates to:
  /// **'Print layout created'**
  String get activityPrintLayout;

  /// No description provided for @pagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String pagesCount(int count);

  /// No description provided for @cameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get cameraTitle;

  /// No description provided for @cameraFlashOn.
  ///
  /// In en, this message translates to:
  /// **'Flash on'**
  String get cameraFlashOn;

  /// No description provided for @cameraFlashOff.
  ///
  /// In en, this message translates to:
  /// **'Flash off'**
  String get cameraFlashOff;

  /// No description provided for @cameraFlashAuto.
  ///
  /// In en, this message translates to:
  /// **'Flash auto'**
  String get cameraFlashAuto;

  /// No description provided for @cameraFlashTorch.
  ///
  /// In en, this message translates to:
  /// **'Light stays on'**
  String get cameraFlashTorch;

  /// No description provided for @cameraTooDark.
  ///
  /// In en, this message translates to:
  /// **'Too dark · tap ⚡ for light'**
  String get cameraTooDark;

  /// Camera hint in ID card and passport modes when a bright reflection (plastic sleeve, laminate) sits on the card and would hide its text.
  ///
  /// In en, this message translates to:
  /// **'Glare on the card · tilt it a little'**
  String get cameraGlare;

  /// No description provided for @cameraGuideFront.
  ///
  /// In en, this message translates to:
  /// **'Front side'**
  String get cameraGuideFront;

  /// No description provided for @cameraGuideBack.
  ///
  /// In en, this message translates to:
  /// **'Back side'**
  String get cameraGuideBack;

  /// No description provided for @cameraGuidePassport.
  ///
  /// In en, this message translates to:
  /// **'Passport data page'**
  String get cameraGuidePassport;

  /// No description provided for @cameraGuideDocument.
  ///
  /// In en, this message translates to:
  /// **'Page {n} · hold the phone flat over the page'**
  String cameraGuideDocument(int n);

  /// No description provided for @cameraDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get cameraDone;

  /// No description provided for @cameraPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera access needed'**
  String get cameraPermissionTitle;

  /// No description provided for @cameraPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox needs the camera to scan documents. You can allow it in Settings.'**
  String get cameraPermissionBody;

  /// No description provided for @cameraOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get cameraOpenSettings;

  /// No description provided for @cameraImportInstead.
  ///
  /// In en, this message translates to:
  /// **'Import instead'**
  String get cameraImportInstead;

  /// No description provided for @adjustTitle.
  ///
  /// In en, this message translates to:
  /// **'Adjust edges'**
  String get adjustTitle;

  /// No description provided for @adjustHint.
  ///
  /// In en, this message translates to:
  /// **'Drag the corners to fit the document'**
  String get adjustHint;

  /// No description provided for @adjustAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get adjustAuto;

  /// No description provided for @adjustRotateLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get adjustRotateLeft;

  /// No description provided for @adjustRotateRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get adjustRotateRight;

  /// No description provided for @adjustRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get adjustRetake;

  /// No description provided for @adjustDeletePage.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get adjustDeletePage;

  /// No description provided for @adjustFindingEdges.
  ///
  /// In en, this message translates to:
  /// **'Finding edges…'**
  String get adjustFindingEdges;

  /// No description provided for @adjustNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get adjustNext;

  /// No description provided for @pageImageMissing.
  ///
  /// In en, this message translates to:
  /// **'Image missing'**
  String get pageImageMissing;

  /// No description provided for @updateSoftTitle.
  ///
  /// In en, this message translates to:
  /// **'New update available'**
  String get updateSoftTitle;

  /// No description provided for @updateSoftBody.
  ///
  /// In en, this message translates to:
  /// **'A new version of Flash Dox is ready, with fixes and improvements. It downloads in the background while you keep working.'**
  String get updateSoftBody;

  /// No description provided for @updateSoftUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateSoftUpdate;

  /// No description provided for @updateSoftLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get updateSoftLater;

  /// No description provided for @updateDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Update downloaded'**
  String get updateDownloaded;

  /// No description provided for @updateRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get updateRestart;

  /// No description provided for @adjustCheckCorners.
  ///
  /// In en, this message translates to:
  /// **'Check the corners on page {page}'**
  String adjustCheckCorners(int page);

  /// No description provided for @enhanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Enhance'**
  String get enhanceTitle;

  /// No description provided for @enhanceBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get enhanceBrightness;

  /// No description provided for @enhanceContrast.
  ///
  /// In en, this message translates to:
  /// **'Contrast'**
  String get enhanceContrast;

  /// No description provided for @enhanceAppliedAll.
  ///
  /// In en, this message translates to:
  /// **'Applied to all {n} pages'**
  String enhanceAppliedAll(int n);

  /// No description provided for @enhanceHoldToCompare.
  ///
  /// In en, this message translates to:
  /// **'Hold to compare'**
  String get enhanceHoldToCompare;

  /// No description provided for @enhanceCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get enhanceCompare;

  /// No description provided for @enhanceAllPagesShort.
  ///
  /// In en, this message translates to:
  /// **'All pages'**
  String get enhanceAllPagesShort;

  /// No description provided for @fingersFound.
  ///
  /// In en, this message translates to:
  /// **'Fingers found'**
  String get fingersFound;

  /// No description provided for @fingersRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get fingersRemove;

  /// No description provided for @fingersRemoved.
  ///
  /// In en, this message translates to:
  /// **'Fingers removed'**
  String get fingersRemoved;

  /// No description provided for @enhanceDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get enhanceDone;

  /// No description provided for @enhanceReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get enhanceReset;

  /// No description provided for @enhancePenMarks.
  ///
  /// In en, this message translates to:
  /// **'Remove pen marks'**
  String get enhancePenMarks;

  /// No description provided for @enhancePenMarksHint.
  ///
  /// In en, this message translates to:
  /// **'Blue and red pen. Printed text stays.'**
  String get enhancePenMarksHint;

  /// No description provided for @enhanceEnhancing.
  ///
  /// In en, this message translates to:
  /// **'Enhancing…'**
  String get enhanceEnhancing;

  /// No description provided for @filterOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get filterOriginal;

  /// No description provided for @filterAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get filterAuto;

  /// No description provided for @filterColorBoost.
  ///
  /// In en, this message translates to:
  /// **'Color boost'**
  String get filterColorBoost;

  /// No description provided for @filterGrayscale.
  ///
  /// In en, this message translates to:
  /// **'Grayscale'**
  String get filterGrayscale;

  /// No description provided for @filterIdColor.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get filterIdColor;

  /// No description provided for @filterBwPrint.
  ///
  /// In en, this message translates to:
  /// **'B&W'**
  String get filterBwPrint;

  /// No description provided for @filterFdMagic.
  ///
  /// In en, this message translates to:
  /// **'✦ FD Magic'**
  String get filterFdMagic;

  /// No description provided for @viewerEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get viewerEdit;

  /// No description provided for @viewerText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get viewerText;

  /// No description provided for @viewerPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get viewerPrint;

  /// No description provided for @viewerWhatsApp.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp'**
  String get viewerWhatsApp;

  /// No description provided for @viewerShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get viewerShare;

  /// No description provided for @viewerAddPages.
  ///
  /// In en, this message translates to:
  /// **'Add pages'**
  String get viewerAddPages;

  /// No description provided for @viewerRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get viewerRename;

  /// No description provided for @viewerReorder.
  ///
  /// In en, this message translates to:
  /// **'Reorder pages'**
  String get viewerReorder;

  /// No description provided for @viewerDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete document'**
  String get viewerDelete;

  /// No description provided for @viewerDeletePage.
  ///
  /// In en, this message translates to:
  /// **'Delete page'**
  String get viewerDeletePage;

  /// No description provided for @viewerPageOf.
  ///
  /// In en, this message translates to:
  /// **'{n} of {total}'**
  String viewerPageOf(int n, int total);

  /// No description provided for @viewerUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get viewerUntitled;

  /// No description provided for @renameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename document'**
  String get renameTitle;

  /// No description provided for @renameHint.
  ///
  /// In en, this message translates to:
  /// **'Document name'**
  String get renameHint;

  /// No description provided for @deleteDocTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this document?'**
  String get deleteDocTitle;

  /// No description provided for @deleteDocBody.
  ///
  /// In en, this message translates to:
  /// **'All pages will be removed from your phone. This can\'t be undone.'**
  String get deleteDocBody;

  /// No description provided for @deletePageTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this page?'**
  String get deletePageTitle;

  /// No description provided for @deletePageBody.
  ///
  /// In en, this message translates to:
  /// **'The page will be removed from the document.'**
  String get deletePageBody;

  /// No description provided for @ocrTitle.
  ///
  /// In en, this message translates to:
  /// **'Extracted text'**
  String get ocrTitle;

  /// No description provided for @ocrThisPage.
  ///
  /// In en, this message translates to:
  /// **'This page'**
  String get ocrThisPage;

  /// No description provided for @ocrAllPages.
  ///
  /// In en, this message translates to:
  /// **'All pages'**
  String get ocrAllPages;

  /// No description provided for @ocrEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get ocrEdit;

  /// No description provided for @ocrCopyAll.
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get ocrCopyAll;

  /// No description provided for @ocrShareTxt.
  ///
  /// In en, this message translates to:
  /// **'Share .txt'**
  String get ocrShareTxt;

  /// No description provided for @ocrCopied.
  ///
  /// In en, this message translates to:
  /// **'Text copied'**
  String get ocrCopied;

  /// No description provided for @ocrEmpty.
  ///
  /// In en, this message translates to:
  /// **'No text found on this page'**
  String get ocrEmpty;

  /// No description provided for @ocrWorking.
  ///
  /// In en, this message translates to:
  /// **'Reading text…'**
  String get ocrWorking;

  /// No description provided for @ocrPageSeparator.
  ///
  /// In en, this message translates to:
  /// **'--- Page {n} ---'**
  String ocrPageSeparator(int n);

  /// No description provided for @shareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareTitle;

  /// No description provided for @shareFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get shareFormat;

  /// No description provided for @sharePdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get sharePdf;

  /// No description provided for @shareJpg.
  ///
  /// In en, this message translates to:
  /// **'JPG'**
  String get shareJpg;

  /// No description provided for @sharePng.
  ///
  /// In en, this message translates to:
  /// **'PNG'**
  String get sharePng;

  /// No description provided for @shareQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get shareQuality;

  /// No description provided for @shareQualityStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get shareQualityStandard;

  /// No description provided for @shareQualityHigh.
  ///
  /// In en, this message translates to:
  /// **'Best for printing'**
  String get shareQualityHigh;

  /// No description provided for @shareQualitySmall.
  ///
  /// In en, this message translates to:
  /// **'Smaller file'**
  String get shareQualitySmall;

  /// No description provided for @shareSummaryStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard quality'**
  String get shareSummaryStandard;

  /// No description provided for @shareSummaryNoLimit.
  ///
  /// In en, this message translates to:
  /// **'no size limit'**
  String get shareSummaryNoLimit;

  /// No description provided for @shareImageType.
  ///
  /// In en, this message translates to:
  /// **'Image type'**
  String get shareImageType;

  /// No description provided for @printTips.
  ///
  /// In en, this message translates to:
  /// **'Printing tips'**
  String get printTips;

  /// No description provided for @printTipsDuplexShort.
  ///
  /// In en, this message translates to:
  /// **'Double-sided, flip on long edge, 100% size'**
  String get printTipsDuplexShort;

  /// No description provided for @printTipsShort.
  ///
  /// In en, this message translates to:
  /// **'Print at 100% size'**
  String get printTipsShort;

  /// No description provided for @printNoCutGuides.
  ///
  /// In en, this message translates to:
  /// **'No cut guides'**
  String get printNoCutGuides;

  /// No description provided for @printSwapped.
  ///
  /// In en, this message translates to:
  /// **'Front & back swapped'**
  String get printSwapped;

  /// No description provided for @printCutGuidesHint.
  ///
  /// In en, this message translates to:
  /// **'Thin marks to cut the cards out'**
  String get printCutGuidesHint;

  /// No description provided for @printSwapHint.
  ///
  /// In en, this message translates to:
  /// **'Use this if the back prints behind the wrong card.'**
  String get printSwapHint;

  /// No description provided for @printSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap'**
  String get printSwap;

  /// No description provided for @printCopies.
  ///
  /// In en, this message translates to:
  /// **'Copies per sheet'**
  String get printCopies;

  /// No description provided for @photoCutLinesHint.
  ///
  /// In en, this message translates to:
  /// **'Dashed lines to cut the photos out'**
  String get photoCutLinesHint;

  /// No description provided for @sharePageSize.
  ///
  /// In en, this message translates to:
  /// **'Page size'**
  String get sharePageSize;

  /// No description provided for @sharePageAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get sharePageAuto;

  /// No description provided for @sharePageA4.
  ///
  /// In en, this message translates to:
  /// **'A4'**
  String get sharePageA4;

  /// No description provided for @sharePageLetter.
  ///
  /// In en, this message translates to:
  /// **'Letter'**
  String get sharePageLetter;

  /// No description provided for @sharePageFit.
  ///
  /// In en, this message translates to:
  /// **'Same as scan'**
  String get sharePageFit;

  /// No description provided for @sharePageFitHint.
  ///
  /// In en, this message translates to:
  /// **'Page is the shape of your scan, no margins'**
  String get sharePageFitHint;

  /// No description provided for @sharePageAutoRecommended.
  ///
  /// In en, this message translates to:
  /// **'Auto (recommended)'**
  String get sharePageAutoRecommended;

  /// No description provided for @shareMoreOptions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get shareMoreOptions;

  /// No description provided for @shareFooter.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox footer'**
  String get shareFooter;

  /// No description provided for @settingsFooter.
  ///
  /// In en, this message translates to:
  /// **'Add Flash Dox footer to pages'**
  String get settingsFooter;

  /// No description provided for @shareImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get shareImages;

  /// No description provided for @shareQualityPerPage.
  ///
  /// In en, this message translates to:
  /// **'~{size} per page'**
  String shareQualityPerPage(String size);

  /// No description provided for @shareFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get shareFileName;

  /// No description provided for @shareButton.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareButton;

  /// No description provided for @shareSaveToPhone.
  ///
  /// In en, this message translates to:
  /// **'Save to phone'**
  String get shareSaveToPhone;

  /// No description provided for @shareSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to phone'**
  String get shareSaved;

  /// No description provided for @sharePreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get sharePreparing;

  /// No description provided for @pagePreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get pagePreparing;

  /// No description provided for @enhanceFacePicked.
  ///
  /// In en, this message translates to:
  /// **'Card filter picked – photo on page'**
  String get enhanceFacePicked;

  /// Chip on Enhance when a Document page opened on the Card filter because it is shaped like a bank or ID card.
  ///
  /// In en, this message translates to:
  /// **'Card filter picked – card shape'**
  String get enhanceCardShapePicked;

  /// No description provided for @detectTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Detection test'**
  String get detectTestTitle;

  /// No description provided for @detectTestBody.
  ///
  /// In en, this message translates to:
  /// **'Each import or scan saves the photo and the corners found to Pictures/Flash Dox/Test, and the detection line to Download/Flash Dox/Test. These are often private papers: turn it off when you are done.'**
  String get detectTestBody;

  /// No description provided for @detectTestSwitch.
  ///
  /// In en, this message translates to:
  /// **'Save detection test files'**
  String get detectTestSwitch;

  /// No description provided for @liveFrameSwitch.
  ///
  /// In en, this message translates to:
  /// **'Save live frame'**
  String get liveFrameSwitch;

  /// No description provided for @saveOriginalsSwitch.
  ///
  /// In en, this message translates to:
  /// **'Save original photos'**
  String get saveOriginalsSwitch;

  /// No description provided for @saveOriginalsSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'Every camera photo, exactly as taken, also goes to Pictures/Flash Dox/fd_originals.'**
  String get saveOriginalsSwitchBody;

  /// No description provided for @liveFrameSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'While the camera is open, saves what the page outline sees (one picture every 2 s, up to 5) to Pictures/Flash Dox/fd_train.'**
  String get liveFrameSwitchBody;

  /// No description provided for @shareWatchVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get shareWatchVideo;

  /// No description provided for @printTitle.
  ///
  /// In en, this message translates to:
  /// **'Print layout'**
  String get printTitle;

  /// No description provided for @printOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get printOutput;

  /// No description provided for @printOutputImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get printOutputImage;

  /// No description provided for @printOutputDoubleSided.
  ///
  /// In en, this message translates to:
  /// **'PDF\ndouble-sided'**
  String get printOutputDoubleSided;

  /// No description provided for @printOutputOnePage.
  ///
  /// In en, this message translates to:
  /// **'PDF\none page'**
  String get printOutputOnePage;

  /// No description provided for @printActualSize.
  ///
  /// In en, this message translates to:
  /// **'Print at 100% / Actual size, flip on long edge.'**
  String get printActualSize;

  /// No description provided for @printShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get printShare;

  /// No description provided for @printSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get printSave;

  /// No description provided for @printNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Not available for this document'**
  String get printNotAvailable;

  /// No description provided for @unlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock with a short video'**
  String get unlockTitle;

  /// No description provided for @unlockBody.
  ///
  /// In en, this message translates to:
  /// **'Watch one video to unlock {feature} for this export.'**
  String unlockBody(String feature);

  /// No description provided for @unlockWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch video'**
  String get unlockWatch;

  /// No description provided for @unlockNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get unlockNotNow;

  /// No description provided for @unlockOffline.
  ///
  /// In en, this message translates to:
  /// **'Needs internet for the video. Free options still work.'**
  String get unlockOffline;

  /// No description provided for @unlockLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading video…'**
  String get unlockLoading;

  /// No description provided for @featureHighQuality.
  ///
  /// In en, this message translates to:
  /// **'High quality'**
  String get featureHighQuality;

  /// No description provided for @featurePng.
  ///
  /// In en, this message translates to:
  /// **'PNG export'**
  String get featurePng;

  /// No description provided for @featureAllPagesText.
  ///
  /// In en, this message translates to:
  /// **'All pages'**
  String get featureAllPagesText;

  /// No description provided for @featureMoreCopies.
  ///
  /// In en, this message translates to:
  /// **'More copies'**
  String get featureMoreCopies;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsScan.
  ///
  /// In en, this message translates to:
  /// **'Scanning'**
  String get settingsScan;

  /// No description provided for @settingsDefaultFilter.
  ///
  /// In en, this message translates to:
  /// **'Default filter'**
  String get settingsDefaultFilter;

  /// No description provided for @settingsShare.
  ///
  /// In en, this message translates to:
  /// **'Sharing'**
  String get settingsShare;

  /// No description provided for @settingsDefaultFormat.
  ///
  /// In en, this message translates to:
  /// **'Default format'**
  String get settingsDefaultFormat;

  /// No description provided for @settingsDefaultPageSize.
  ///
  /// In en, this message translates to:
  /// **'PDF page size'**
  String get settingsDefaultPageSize;

  /// No description provided for @settingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get settingsStorage;

  /// No description provided for @settingsStorageUsed.
  ///
  /// In en, this message translates to:
  /// **'Used by Flash Dox'**
  String get settingsStorageUsed;

  /// No description provided for @settingsClearTemp.
  ///
  /// In en, this message translates to:
  /// **'Clear temporary files'**
  String get settingsClearTemp;

  /// No description provided for @settingsClearedTemp.
  ///
  /// In en, this message translates to:
  /// **'Temporary files cleared'**
  String get settingsClearedTemp;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get settingsPrivacy;

  /// No description provided for @settingsFaq.
  ///
  /// In en, this message translates to:
  /// **'FAQ'**
  String get settingsFaq;

  /// No description provided for @settingsRate.
  ///
  /// In en, this message translates to:
  /// **'Rate Flash Dox'**
  String get settingsRate;

  /// No description provided for @settingsShareApp.
  ///
  /// In en, this message translates to:
  /// **'Share the app'**
  String get settingsShareApp;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox · version {v}'**
  String settingsVersion(String v);

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @commonUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get commonUndo;

  /// No description provided for @homeSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String homeSelectedCount(int count);

  /// No description provided for @homeSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get homeSelectAll;

  /// No description provided for @homeDeleteManyTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete 1 document?} other{Delete {count} documents?}}'**
  String homeDeleteManyTitle(int count);

  /// No description provided for @homeDeleteManyBody.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be undone from the app.'**
  String get homeDeleteManyBody;

  /// No description provided for @homeDeletedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 document deleted} other{{count} documents deleted}}'**
  String homeDeletedMany(int count);

  /// No description provided for @commonSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// No description provided for @commonOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get commonOk;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get commonSelectAll;

  /// No description provided for @commonCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get commonCopy;

  /// No description provided for @errorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get errorGeneric;

  /// No description provided for @errorStorage.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t write to storage'**
  String get errorStorage;

  /// No description provided for @errorImage.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t process the image'**
  String get errorImage;

  /// No description provided for @errorOcr.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read text from the image'**
  String get errorOcr;

  /// No description provided for @errorPdf.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t build the PDF'**
  String get errorPdf;

  /// No description provided for @errorPermission.
  ///
  /// In en, this message translates to:
  /// **'Permission needed'**
  String get errorPermission;

  /// No description provided for @errorOffline.
  ///
  /// In en, this message translates to:
  /// **'No internet connection'**
  String get errorOffline;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'Scan. Clean. Share.'**
  String get splashTagline;

  /// No description provided for @homeHeadline.
  ///
  /// In en, this message translates to:
  /// **'What are we scanning today?'**
  String get homeHeadline;

  /// No description provided for @homeDocument.
  ///
  /// In en, this message translates to:
  /// **'Docs'**
  String get homeDocument;

  /// No description provided for @homeSortLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get homeSortLatest;

  /// No description provided for @homeSortOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get homeSortOldest;

  /// No description provided for @homeSortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get homeSortName;

  /// No description provided for @homeSortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort documents'**
  String get homeSortBy;

  /// No description provided for @homeNoResults.
  ///
  /// In en, this message translates to:
  /// **'No documents match your search'**
  String get homeNoResults;

  /// No description provided for @commonMore.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get commonMore;

  /// No description provided for @cameraFlashOnShort.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get cameraFlashOnShort;

  /// No description provided for @cameraFlashOffShort.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get cameraFlashOffShort;

  /// No description provided for @cameraTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get cameraTakePhoto;

  /// No description provided for @cameraReview.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Review 1 page} other{Review {count} pages}}'**
  String cameraReview(int count);

  /// No description provided for @cameraRemoveLast.
  ///
  /// In en, this message translates to:
  /// **'Remove last capture'**
  String get cameraRemoveLast;

  /// No description provided for @pageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {n} of {total}'**
  String pageOfTotal(int n, int total);

  /// No description provided for @viewerCounter.
  ///
  /// In en, this message translates to:
  /// **'{n} / {total}'**
  String viewerCounter(int n, int total);

  /// No description provided for @viewerHoldToReorder.
  ///
  /// In en, this message translates to:
  /// **'Hold to reorder'**
  String get viewerHoldToReorder;

  /// No description provided for @dateTodayAt.
  ///
  /// In en, this message translates to:
  /// **'Today, {time}'**
  String dateTodayAt(String time);

  /// No description provided for @dateYesterdayAt.
  ///
  /// In en, this message translates to:
  /// **'Yesterday, {time}'**
  String dateYesterdayAt(String time);

  /// No description provided for @ocrHint.
  ///
  /// In en, this message translates to:
  /// **'Read on your phone · works offline · you can edit before copying'**
  String get ocrHint;

  /// No description provided for @ocrTxt.
  ///
  /// In en, this message translates to:
  /// **'.txt'**
  String get ocrTxt;

  /// No description provided for @ocrPrevPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get ocrPrevPage;

  /// No description provided for @ocrNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get ocrNextPage;

  /// No description provided for @shareOneFile.
  ///
  /// In en, this message translates to:
  /// **'1 file'**
  String get shareOneFile;

  /// No description provided for @shareImagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 image} other{{count} images}}'**
  String shareImagesCount(int count);

  /// No description provided for @shareQualityStandardHint.
  ///
  /// In en, this message translates to:
  /// **'Smaller file · for sharing'**
  String get shareQualityStandardHint;

  /// No description provided for @shareQualityHighHint.
  ///
  /// In en, this message translates to:
  /// **'Best for printing'**
  String get shareQualityHighHint;

  /// No description provided for @shareButtonFormat.
  ///
  /// In en, this message translates to:
  /// **'Share {format}'**
  String shareButtonFormat(String format);

  /// No description provided for @printSheetCaption.
  ///
  /// In en, this message translates to:
  /// **'A4 · cards at real size, {w} × {h} mm'**
  String printSheetCaption(String w, String h);

  /// No description provided for @printTipDuplex.
  ///
  /// In en, this message translates to:
  /// **'Print double-sided, {flip}, at {scale}. Each back lands behind its front.'**
  String printTipDuplex(String flip, String scale);

  /// No description provided for @printTipSingle.
  ///
  /// In en, this message translates to:
  /// **'Print at {scale} so cards come out at their real size.'**
  String printTipSingle(String scale);

  /// No description provided for @printTipFlip.
  ///
  /// In en, this message translates to:
  /// **'flip on long edge'**
  String get printTipFlip;

  /// No description provided for @printTipScale.
  ///
  /// In en, this message translates to:
  /// **'100% / Actual size'**
  String get printTipScale;

  /// No description provided for @printShareImage.
  ///
  /// In en, this message translates to:
  /// **'Share image'**
  String get printShareImage;

  /// No description provided for @unlockFeatureTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock {feature}'**
  String unlockFeatureTitle(String feature);

  /// No description provided for @unlockBodyHighQuality.
  ///
  /// In en, this message translates to:
  /// **'Watch a short video to export this file at full resolution.'**
  String get unlockBodyHighQuality;

  /// No description provided for @unlockBodyPng.
  ///
  /// In en, this message translates to:
  /// **'Watch a short video to export lossless PNG images.'**
  String get unlockBodyPng;

  /// No description provided for @unlockBodyAllPagesText.
  ///
  /// In en, this message translates to:
  /// **'Watch a short video to read the text of every page at once.'**
  String get unlockBodyAllPagesText;

  /// No description provided for @unlockBodyMoreCopies.
  ///
  /// In en, this message translates to:
  /// **'Watch a short video to fit more copies on one sheet.'**
  String get unlockBodyMoreCopies;

  /// No description provided for @unlockFreeNote.
  ///
  /// In en, this message translates to:
  /// **'Scanning, editing and standard sharing always stay free.'**
  String get unlockFreeNote;

  /// No description provided for @unlockNeedsInternet.
  ///
  /// In en, this message translates to:
  /// **'Needs internet for the video'**
  String get unlockNeedsInternet;

  /// No description provided for @settingsChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get settingsChoose;

  /// No description provided for @addFromCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get addFromCamera;

  /// No description provided for @backLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave Flash Dox?'**
  String get backLeaveTitle;

  /// No description provided for @backLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get backLeave;

  /// No description provided for @backStay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get backStay;

  /// No description provided for @discardScanTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Discard 1 scan?} other{Discard {count} scans?}}'**
  String discardScanTitle(int count);

  /// No description provided for @discardScan.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discardScan;

  /// No description provided for @keepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get keepEditing;

  /// No description provided for @homeDraftTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You have 1 unsaved page} other{You have {count} unsaved pages}}'**
  String homeDraftTitle(int count);

  /// No description provided for @homeDraftContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get homeDraftContinue;

  /// Screen-reader label while Home's document list loads (shimmer rows).
  ///
  /// In en, this message translates to:
  /// **'Loading your documents'**
  String get homeLoading;

  /// Second line of the Home card offering a scan that was not saved (the app was closed or crashed).
  ///
  /// In en, this message translates to:
  /// **'Pick up where you left off'**
  String get homeDraftSubtitle;

  /// No description provided for @keepPagesTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Keep your page?} other{Keep your {count} pages?}}'**
  String keepPagesTitle(int count);

  /// No description provided for @keepPagesSave.
  ///
  /// In en, this message translates to:
  /// **'Save as document'**
  String get keepPagesSave;

  /// No description provided for @signRotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate'**
  String get signRotate;

  /// No description provided for @keepPagesSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved as a document. Open it from Home.'**
  String get keepPagesSaved;

  /// No description provided for @adjustEdgesNotFound.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find the edges — drag the corners'**
  String get adjustEdgesNotFound;

  /// No description provided for @settingsShutterSound.
  ///
  /// In en, this message translates to:
  /// **'Shutter sound'**
  String get settingsShutterSound;

  /// v1.4 B21-1: Settings → Scanning switch; the page text decides which way up a page is
  ///
  /// In en, this message translates to:
  /// **'Auto-rotate pages'**
  String get settingsAutoRotate;

  /// No description provided for @settingsDefaultQuality.
  ///
  /// In en, this message translates to:
  /// **'Default quality'**
  String get settingsDefaultQuality;

  /// No description provided for @printCutGuides.
  ///
  /// In en, this message translates to:
  /// **'Cut guides'**
  String get printCutGuides;

  /// No description provided for @printSwapSides.
  ///
  /// In en, this message translates to:
  /// **'Swap front & back'**
  String get printSwapSides;

  /// No description provided for @printSheetTitleFronts.
  ///
  /// In en, this message translates to:
  /// **'Sheet {n} of {total} · Fronts · print first'**
  String printSheetTitleFronts(int n, int total);

  /// No description provided for @printSheetTitleBacks.
  ///
  /// In en, this message translates to:
  /// **'Sheet {n} of {total} · Backs · print on the back of sheet {front}'**
  String printSheetTitleBacks(int n, int total, int front);

  /// No description provided for @printSheetOf.
  ///
  /// In en, this message translates to:
  /// **'Sheet {n} of {total}'**
  String printSheetOf(int n, int total);

  /// No description provided for @shareLayout.
  ///
  /// In en, this message translates to:
  /// **'Layout'**
  String get shareLayout;

  /// No description provided for @shareLayoutOneImage.
  ///
  /// In en, this message translates to:
  /// **'One image (front + back)'**
  String get shareLayoutOneImage;

  /// No description provided for @shareLayoutSeparate.
  ///
  /// In en, this message translates to:
  /// **'Separate images'**
  String get shareLayoutSeparate;

  /// No description provided for @defaultDocName.
  ///
  /// In en, this message translates to:
  /// **'FD Scanner'**
  String get defaultDocName;

  /// No description provided for @cameraRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get cameraRetake;

  /// No description provided for @cameraDark.
  ///
  /// In en, this message translates to:
  /// **'It\'s dark — turn on the flash for a sharper scan.'**
  String get cameraDark;

  /// No description provided for @cameraUnreadable.
  ///
  /// In en, this message translates to:
  /// **'That photo couldn\'t be read. Please take it again.'**
  String get cameraUnreadable;

  /// No description provided for @cameraStorageLow.
  ///
  /// In en, this message translates to:
  /// **'Your phone storage is almost full — scans may be slow.'**
  String get cameraStorageLow;

  /// No description provided for @cameraStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Not enough storage to save scans. Free up space and try again.'**
  String get cameraStorageFull;

  /// No description provided for @saveStorageLow.
  ///
  /// In en, this message translates to:
  /// **'Your phone is almost full. Flash Dox may not be able to save new scans.'**
  String get saveStorageLow;

  /// No description provided for @cameraPreparingProgress.
  ///
  /// In en, this message translates to:
  /// **'Preparing {done} of {total}…'**
  String cameraPreparingProgress(int done, int total);

  /// No description provided for @settingsMagneticEdges.
  ///
  /// In en, this message translates to:
  /// **'Magnetic edges'**
  String get settingsMagneticEdges;

  /// No description provided for @cameraStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting camera…'**
  String get cameraStarting;

  /// v1.4 B1-1: the preview stayed black after one reopen.
  ///
  /// In en, this message translates to:
  /// **'Camera didn\'t start · Tap to retry'**
  String get cameraNotStarted;

  /// No description provided for @cameraHintDocument.
  ///
  /// In en, this message translates to:
  /// **'Hold the phone flat over the page'**
  String get cameraHintDocument;

  /// No description provided for @cameraHoldStill.
  ///
  /// In en, this message translates to:
  /// **'Hold still…'**
  String get cameraHoldStill;

  /// No description provided for @cameraLowLight.
  ///
  /// In en, this message translates to:
  /// **'Low light: turn on flash'**
  String get cameraLowLight;

  /// No description provided for @adjustBlurry.
  ///
  /// In en, this message translates to:
  /// **'Photo looks blurry'**
  String get adjustBlurry;

  /// No description provided for @cameraHintCard.
  ///
  /// In en, this message translates to:
  /// **'Fit the card in the frame'**
  String get cameraHintCard;

  /// No description provided for @enhanceAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjust'**
  String get enhanceAdjust;

  /// No description provided for @enhanceEdges.
  ///
  /// In en, this message translates to:
  /// **'Edges'**
  String get enhanceEdges;

  /// No description provided for @enhanceCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get enhanceCrop;

  /// No description provided for @enhanceApplyAll.
  ///
  /// In en, this message translates to:
  /// **'Apply to all'**
  String get enhanceApplyAll;

  /// v1.4 B21-6: snackbar after a filter is picked on one page of a scan with 2 or more pages
  ///
  /// In en, this message translates to:
  /// **'{filter} on this page'**
  String enhanceOnThisPage(String filter);

  /// No description provided for @enhanceApplyAllN.
  ///
  /// In en, this message translates to:
  /// **'Apply to all {n}'**
  String enhanceApplyAllN(int n);

  /// No description provided for @enhanceZoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get enhanceZoomIn;

  /// No description provided for @enhanceZoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get enhanceZoomOut;

  /// No description provided for @sharePageFailed.
  ///
  /// In en, this message translates to:
  /// **'Page {page} couldn\'t be enhanced'**
  String sharePageFailed(int page);

  /// No description provided for @sharePageFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Try again, or use this page without its filter.'**
  String get sharePageFailedBody;

  /// No description provided for @sharePageWithoutFilter.
  ///
  /// In en, this message translates to:
  /// **'Use without filter'**
  String get sharePageWithoutFilter;

  /// No description provided for @sharePreparingPages.
  ///
  /// In en, this message translates to:
  /// **'Enhancing page {done} of {total}…'**
  String sharePreparingPages(int done, int total);

  /// No description provided for @homeTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get homeTools;

  /// No description provided for @toolPassportPhoto.
  ///
  /// In en, this message translates to:
  /// **'Passport photo'**
  String get toolPassportPhoto;

  /// No description provided for @toolSign.
  ///
  /// In en, this message translates to:
  /// **'Sign document'**
  String get toolSign;

  /// No description provided for @toolShrinkPdf.
  ///
  /// In en, this message translates to:
  /// **'Shrink PDF'**
  String get toolShrinkPdf;

  /// No description provided for @toolExtractText.
  ///
  /// In en, this message translates to:
  /// **'Extract text'**
  String get toolExtractText;

  /// No description provided for @pickDocumentEmpty.
  ///
  /// In en, this message translates to:
  /// **'No documents yet. Scan one first.'**
  String get pickDocumentEmpty;

  /// No description provided for @shareMaxSize.
  ///
  /// In en, this message translates to:
  /// **'Max file size'**
  String get shareMaxSize;

  /// No description provided for @shareMaxSizeHint.
  ///
  /// In en, this message translates to:
  /// **'For upload limits on forms and portals'**
  String get shareMaxSizeHint;

  /// No description provided for @maxSizeNoLimit.
  ///
  /// In en, this message translates to:
  /// **'No limit'**
  String get maxSizeNoLimit;

  /// No description provided for @maxSizeUnder.
  ///
  /// In en, this message translates to:
  /// **'Under {size}'**
  String maxSizeUnder(String size);

  /// No description provided for @maxSizeBody.
  ///
  /// In en, this message translates to:
  /// **'The PDF is shrunk until it fits. Use this when a form or portal limits the upload size.'**
  String get maxSizeBody;

  /// No description provided for @maxSizeNoteOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original size'**
  String get maxSizeNoteOriginal;

  /// No description provided for @maxSizeNote1mb.
  ///
  /// In en, this message translates to:
  /// **'Email and most portals'**
  String get maxSizeNote1mb;

  /// No description provided for @maxSizeNote500kb.
  ///
  /// In en, this message translates to:
  /// **'Common form limit'**
  String get maxSizeNote500kb;

  /// No description provided for @maxSizeNote200kb.
  ///
  /// In en, this message translates to:
  /// **'Small text may get soft'**
  String get maxSizeNote200kb;

  /// No description provided for @maxSizeTagBest.
  ///
  /// In en, this message translates to:
  /// **'Best'**
  String get maxSizeTagBest;

  /// No description provided for @maxSizeTagSharp.
  ///
  /// In en, this message translates to:
  /// **'Sharp'**
  String get maxSizeTagSharp;

  /// No description provided for @maxSizeTagGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get maxSizeTagGood;

  /// No description provided for @maxSizeTagReadable.
  ///
  /// In en, this message translates to:
  /// **'Readable'**
  String get maxSizeTagReadable;

  /// No description provided for @maxSizeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get maxSizeCustom;

  /// No description provided for @maxSizeCustomHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 300'**
  String get maxSizeCustomHint;

  /// No description provided for @maxSizeKb.
  ///
  /// In en, this message translates to:
  /// **'KB'**
  String get maxSizeKb;

  /// No description provided for @shareReadySize.
  ///
  /// In en, this message translates to:
  /// **'Ready · {size}'**
  String shareReadySize(String size);

  /// No description provided for @shareHardToRead.
  ///
  /// In en, this message translates to:
  /// **'Small text may be hard to read.'**
  String get shareHardToRead;

  /// No description provided for @shareNeedsGrayscale.
  ///
  /// In en, this message translates to:
  /// **'Can\'t fit in colour. Make it black and white to fit?'**
  String get shareNeedsGrayscale;

  /// No description provided for @shareMakeGrayscale.
  ///
  /// In en, this message translates to:
  /// **'Black and white'**
  String get shareMakeGrayscale;

  /// No description provided for @shareCantFit.
  ///
  /// In en, this message translates to:
  /// **'Can\'t get under {size} without making it unreadable. Try fewer pages or black and white.'**
  String shareCantFit(String size);

  /// No description provided for @shareShrinking.
  ///
  /// In en, this message translates to:
  /// **'Making it fit…'**
  String get shareShrinking;

  /// No description provided for @folderAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get folderAll;

  /// No description provided for @folderBills.
  ///
  /// In en, this message translates to:
  /// **'Bills'**
  String get folderBills;

  /// No description provided for @folderIds.
  ///
  /// In en, this message translates to:
  /// **'IDs'**
  String get folderIds;

  /// No description provided for @folderEducation.
  ///
  /// In en, this message translates to:
  /// **'Education'**
  String get folderEducation;

  /// No description provided for @folderReceipts.
  ///
  /// In en, this message translates to:
  /// **'Receipts'**
  String get folderReceipts;

  /// No description provided for @folderPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get folderPhotos;

  /// No description provided for @viewerInsertAfter.
  ///
  /// In en, this message translates to:
  /// **'Insert after this page'**
  String get viewerInsertAfter;

  /// No description provided for @viewerMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get viewerMove;

  /// No description provided for @testPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Test build'**
  String get testPanelTitle;

  /// No description provided for @testWriteLogs.
  ///
  /// In en, this message translates to:
  /// **'Write logs'**
  String get testWriteLogs;

  /// No description provided for @testWriteLogsBody.
  ///
  /// In en, this message translates to:
  /// **'Off by default. Turn on before testing, then share the log below.'**
  String get testWriteLogsBody;

  /// No description provided for @testLiveOutline.
  ///
  /// In en, this message translates to:
  /// **'Live outline'**
  String get testLiveOutline;

  /// No description provided for @testBentPages.
  ///
  /// In en, this message translates to:
  /// **'Bent-page flattening'**
  String get testBentPages;

  /// No description provided for @testFingers.
  ///
  /// In en, this message translates to:
  /// **'Finger detection'**
  String get testFingers;

  /// No description provided for @testGrain.
  ///
  /// In en, this message translates to:
  /// **'Grain cleaner'**
  String get testGrain;

  /// No description provided for @testFailPage2.
  ///
  /// In en, this message translates to:
  /// **'Make page 2 fail (Share)'**
  String get testFailPage2;

  /// No description provided for @testSharePerfLog.
  ///
  /// In en, this message translates to:
  /// **'Share performance log'**
  String get testSharePerfLog;

  /// No description provided for @testClearPerfLog.
  ///
  /// In en, this message translates to:
  /// **'Clear performance log'**
  String get testClearPerfLog;

  /// No description provided for @testRunTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan timing'**
  String get testRunTitle;

  /// No description provided for @testRunCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy times'**
  String get testRunCopy;

  /// No description provided for @testRunCopied.
  ///
  /// In en, this message translates to:
  /// **'Times copied'**
  String get testRunCopied;

  /// No description provided for @testRunShare.
  ///
  /// In en, this message translates to:
  /// **'Share full log'**
  String get testRunShare;

  /// No description provided for @testCopyLastRun.
  ///
  /// In en, this message translates to:
  /// **'Copy last scan times'**
  String get testCopyLastRun;

  /// No description provided for @testShareCrashLog.
  ///
  /// In en, this message translates to:
  /// **'Share crash log'**
  String get testShareCrashLog;

  /// No description provided for @savedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to {folder}'**
  String savedTo(String folder);

  /// No description provided for @saveOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get saveOpen;

  /// No description provided for @saveNeedsStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow saving to your phone'**
  String get saveNeedsStorageTitle;

  /// No description provided for @saveNeedsStorageBody.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox needs storage access to put the file in your Pictures or Download folder.'**
  String get saveNeedsStorageBody;

  /// No description provided for @viewerDeleteWholeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete the whole document?'**
  String get viewerDeleteWholeTitle;

  /// No description provided for @viewerPageDeleted.
  ///
  /// In en, this message translates to:
  /// **'Page {number} deleted'**
  String viewerPageDeleted(int number);

  /// No description provided for @backPressAgain.
  ///
  /// In en, this message translates to:
  /// **'Press back again to exit'**
  String get backPressAgain;

  /// No description provided for @homeScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan a document'**
  String get homeScanTitle;

  /// No description provided for @homeScanSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Auto crop · PDF in seconds'**
  String get homeScanSubtitle;

  /// No description provided for @homeRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get homeRecent;

  /// No description provided for @homeDeselectAll.
  ///
  /// In en, this message translates to:
  /// **'Deselect all'**
  String get homeDeselectAll;

  /// No description provided for @homeResultsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No results} =1{1 result} other{{count} results}}'**
  String homeResultsCount(int count);

  /// No description provided for @toolReduceSize.
  ///
  /// In en, this message translates to:
  /// **'Reduce size'**
  String get toolReduceSize;

  /// No description provided for @cameraSettings.
  ///
  /// In en, this message translates to:
  /// **'Camera settings'**
  String get cameraSettings;

  /// No description provided for @reduceTitle.
  ///
  /// In en, this message translates to:
  /// **'Reduce size'**
  String get reduceTitle;

  /// No description provided for @reducePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Make a PDF or photos smaller'**
  String get reducePickTitle;

  /// No description provided for @reduceChoosePdf.
  ///
  /// In en, this message translates to:
  /// **'Choose PDF'**
  String get reduceChoosePdf;

  /// No description provided for @reduceChooseImages.
  ///
  /// In en, this message translates to:
  /// **'Choose images'**
  String get reduceChooseImages;

  /// No description provided for @reduceMaxSize.
  ///
  /// In en, this message translates to:
  /// **'Max file size'**
  String get reduceMaxSize;

  /// No description provided for @reduceMaxSizeEach.
  ///
  /// In en, this message translates to:
  /// **'Max file size, each image'**
  String get reduceMaxSizeEach;

  /// No description provided for @reduceCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get reduceCustom;

  /// No description provided for @reduceCustomKbTitle.
  ///
  /// In en, this message translates to:
  /// **'Max file size in KB'**
  String get reduceCustomKbTitle;

  /// No description provided for @reducePixels.
  ///
  /// In en, this message translates to:
  /// **'Size in pixels'**
  String get reducePixels;

  /// No description provided for @reduceOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get reduceOriginal;

  /// No description provided for @reduceLongSide.
  ///
  /// In en, this message translates to:
  /// **'{px} px long side'**
  String reduceLongSide(int px);

  /// No description provided for @reduceWidth.
  ///
  /// In en, this message translates to:
  /// **'Width'**
  String get reduceWidth;

  /// No description provided for @reduceHeight.
  ///
  /// In en, this message translates to:
  /// **'Height'**
  String get reduceHeight;

  /// No description provided for @reduceKeepShape.
  ///
  /// In en, this message translates to:
  /// **'Keep the shape'**
  String get reduceKeepShape;

  /// No description provided for @reduceFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get reduceFormat;

  /// No description provided for @reduceGo.
  ///
  /// In en, this message translates to:
  /// **'Reduce'**
  String get reduceGo;

  /// No description provided for @reduceWorking.
  ///
  /// In en, this message translates to:
  /// **'Reducing…'**
  String get reduceWorking;

  /// No description provided for @reduceBeforeAfter.
  ///
  /// In en, this message translates to:
  /// **'{before} → {after}'**
  String reduceBeforeAfter(String before, String after);

  /// No description provided for @reducePages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String reducePages(int count);

  /// No description provided for @reduceImages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 image} other{{count} images}}'**
  String reduceImages(int count);

  /// No description provided for @reduceSmallest.
  ///
  /// In en, this message translates to:
  /// **'Smallest possible: {size}'**
  String reduceSmallest(String size);

  /// No description provided for @reduceSaveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Make it anyway'**
  String get reduceSaveAnyway;

  /// No description provided for @reduceSmallestHint.
  ///
  /// In en, this message translates to:
  /// **'This is the smallest at this size. For smaller, choose fewer pixels.'**
  String get reduceSmallestHint;

  /// No description provided for @reduceDone.
  ///
  /// In en, this message translates to:
  /// **'Done!'**
  String get reduceDone;

  /// No description provided for @reduceSmaller.
  ///
  /// In en, this message translates to:
  /// **'{percent}% smaller'**
  String reduceSmaller(int percent);

  /// No description provided for @reduceAnother.
  ///
  /// In en, this message translates to:
  /// **'Reduce another file'**
  String get reduceAnother;

  /// No description provided for @reducePdfWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Text won\'t be selectable'**
  String get reducePdfWarningTitle;

  /// No description provided for @reducePdfWarningBody.
  ///
  /// In en, this message translates to:
  /// **'Reducing turns each page into an image. Text in this PDF won\'t be selectable afterwards.'**
  String get reducePdfWarningBody;

  /// No description provided for @reduceContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get reduceContinue;

  /// No description provided for @reduceOriginalKept.
  ///
  /// In en, this message translates to:
  /// **'The original file is not changed.'**
  String get reduceOriginalKept;

  /// No description provided for @cameraAutoCapture.
  ///
  /// In en, this message translates to:
  /// **'Auto capture'**
  String get cameraAutoCapture;

  /// No description provided for @cameraAutoCaptureHint.
  ///
  /// In en, this message translates to:
  /// **'Takes the photo when the page is found and the phone is still'**
  String get cameraAutoCaptureHint;

  /// No description provided for @cameraHdPhotos.
  ///
  /// In en, this message translates to:
  /// **'HD photos'**
  String get cameraHdPhotos;

  /// No description provided for @cameraHdPhotosHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 16 MP, for small print. Bigger files.'**
  String get cameraHdPhotosHint;

  /// No description provided for @cameraTiltGuide.
  ///
  /// In en, this message translates to:
  /// **'Tilt guide'**
  String get cameraTiltGuide;

  /// No description provided for @cameraTiltGuideHint.
  ///
  /// In en, this message translates to:
  /// **'Tells you when the phone isn\'t flat over the page'**
  String get cameraTiltGuideHint;

  /// No description provided for @cameraGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get cameraGrid;

  /// No description provided for @cameraGridHint.
  ///
  /// In en, this message translates to:
  /// **'Lines to help line up the page'**
  String get cameraGridHint;

  /// No description provided for @cameraShutterSound.
  ///
  /// In en, this message translates to:
  /// **'Shutter sound'**
  String get cameraShutterSound;

  /// No description provided for @cameraShutterSoundHint.
  ///
  /// In en, this message translates to:
  /// **'A click when the photo is taken'**
  String get cameraShutterSoundHint;

  /// No description provided for @cameraAutoCrop.
  ///
  /// In en, this message translates to:
  /// **'Auto crop'**
  String get cameraAutoCrop;

  /// No description provided for @cameraAutoCropHint.
  ///
  /// In en, this message translates to:
  /// **'Off: Adjust edges starts with the whole photo'**
  String get cameraAutoCropHint;

  /// No description provided for @cameraUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get cameraUndo;

  /// v1.4 B22-3: a shot failed to be written
  ///
  /// In en, this message translates to:
  /// **'Photo not saved — tap the shutter again'**
  String get cameraPhotoNotSaved;

  /// No description provided for @cameraPageRemoved.
  ///
  /// In en, this message translates to:
  /// **'Page {number} removed'**
  String cameraPageRemoved(int number);

  /// No description provided for @cameraPageFound.
  ///
  /// In en, this message translates to:
  /// **'Page found · hold still'**
  String get cameraPageFound;

  /// No description provided for @cameraHoldFlat.
  ///
  /// In en, this message translates to:
  /// **'Hold the phone flat'**
  String get cameraHoldFlat;

  /// No description provided for @cameraPointAtPage.
  ///
  /// In en, this message translates to:
  /// **'Point at a page'**
  String get cameraPointAtPage;

  /// No description provided for @cameraHdSlow.
  ///
  /// In en, this message translates to:
  /// **'HD uses more memory and may be slow on this phone.'**
  String get cameraHdSlow;

  /// No description provided for @cameraAutoShort.
  ///
  /// In en, this message translates to:
  /// **'A'**
  String get cameraAutoShort;

  /// No description provided for @cameraHdShort.
  ///
  /// In en, this message translates to:
  /// **'HD'**
  String get cameraHdShort;

  /// No description provided for @dateToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get dateToday;

  /// No description provided for @dateYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get dateYesterday;

  /// No description provided for @sharePages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get sharePages;

  /// No description provided for @sharePagesHint.
  ///
  /// In en, this message translates to:
  /// **'Share all pages or just some'**
  String get sharePagesHint;

  /// No description provided for @sharePagesAll.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String sharePagesAll(int count);

  /// No description provided for @sharePagesSome.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total}'**
  String sharePagesSome(int count, int total);

  /// No description provided for @pagePickerSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} selected'**
  String pagePickerSelected(int count, int total);

  /// No description provided for @pagePickerNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get pagePickerNone;

  /// No description provided for @viewerMovePagesTo.
  ///
  /// In en, this message translates to:
  /// **'Move pages to'**
  String get viewerMovePagesTo;

  /// No description provided for @viewerMoveNewDocument.
  ///
  /// In en, this message translates to:
  /// **'New document'**
  String get viewerMoveNewDocument;

  /// No description provided for @viewerPagesMoved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page moved} other{{count} pages moved}}'**
  String viewerPagesMoved(int count);

  /// No description provided for @viewerDeletePagesTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete 1 page?} other{Delete {count} pages?}}'**
  String viewerDeletePagesTitle(int count);

  /// No description provided for @viewerDeletePagesBody.
  ///
  /// In en, this message translates to:
  /// **'They will be removed from the document.'**
  String get viewerDeletePagesBody;

  /// No description provided for @folderOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get folderOther;

  /// No description provided for @folderEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing in {folder} yet'**
  String folderEmpty(String folder);

  /// No description provided for @smartLooksLike.
  ///
  /// In en, this message translates to:
  /// **'Looks like {kind}'**
  String smartLooksLike(String kind);

  /// No description provided for @smartRenameTo.
  ///
  /// In en, this message translates to:
  /// **'Rename to “{title}” · {folder}'**
  String smartRenameTo(String title, String folder);

  /// No description provided for @smartApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get smartApply;

  /// No description provided for @smartDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss suggestion'**
  String get smartDismiss;

  /// No description provided for @menuMoveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Move to folder'**
  String get menuMoveToFolder;

  /// No description provided for @movedToFolder.
  ///
  /// In en, this message translates to:
  /// **'Moved to {folder}'**
  String movedToFolder(String folder);

  /// No description provided for @sidesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 side} other{{count} sides}}'**
  String sidesCount(int count);

  /// No description provided for @activitySigned.
  ///
  /// In en, this message translates to:
  /// **'Signed'**
  String get activitySigned;

  /// No description provided for @viewerSign.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get viewerSign;

  /// No description provided for @signTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign document'**
  String get signTitle;

  /// No description provided for @signHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to move · drag the corner to resize'**
  String get signHint;

  /// No description provided for @signInk.
  ///
  /// In en, this message translates to:
  /// **'Ink'**
  String get signInk;

  /// No description provided for @signChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get signChange;

  /// No description provided for @signAllPages.
  ///
  /// In en, this message translates to:
  /// **'Sign all pages'**
  String get signAllPages;

  /// No description provided for @signSignedPages.
  ///
  /// In en, this message translates to:
  /// **'Signed {count} pages'**
  String signSignedPages(int count);

  /// No description provided for @signAddDate.
  ///
  /// In en, this message translates to:
  /// **'Add date'**
  String get signAddDate;

  /// No description provided for @signAddSignature.
  ///
  /// In en, this message translates to:
  /// **'Add signature'**
  String get signAddSignature;

  /// No description provided for @signRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get signRemove;

  /// No description provided for @signPrevPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get signPrevPage;

  /// No description provided for @signNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get signNextPage;

  /// No description provided for @mySignatureTitle.
  ///
  /// In en, this message translates to:
  /// **'My signature'**
  String get mySignatureTitle;

  /// No description provided for @mySignatureScan.
  ///
  /// In en, this message translates to:
  /// **'Scan from paper'**
  String get mySignatureScan;

  /// No description provided for @mySignatureDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get mySignatureDraw;

  /// No description provided for @mySignatureInk.
  ///
  /// In en, this message translates to:
  /// **'Ink colour'**
  String get mySignatureInk;

  /// No description provided for @inkBlack.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get inkBlack;

  /// No description provided for @inkBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get inkBlue;

  /// No description provided for @inkOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get inkOriginal;

  /// No description provided for @mySignatureScanTip.
  ///
  /// In en, this message translates to:
  /// **'Sign on white paper with a dark pen, then take a photo. Your signature is saved only on this phone.'**
  String get mySignatureScanTip;

  /// No description provided for @mySignatureDrawTip.
  ///
  /// In en, this message translates to:
  /// **'Sign with your finger in the box. Your signature is saved only on this phone.'**
  String get mySignatureDrawTip;

  /// No description provided for @mySignatureTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get mySignatureTakePhoto;

  /// No description provided for @mySignatureRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get mySignatureRetake;

  /// No description provided for @mySignatureSave.
  ///
  /// In en, this message translates to:
  /// **'Save signature'**
  String get mySignatureSave;

  /// No description provided for @mySignatureBgRemoved.
  ///
  /// In en, this message translates to:
  /// **'Background removed'**
  String get mySignatureBgRemoved;

  /// No description provided for @mySignatureNotFound.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find a signature. Use white paper and a dark pen, and fill the frame.'**
  String get mySignatureNotFound;

  /// No description provided for @mySignatureUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get mySignatureUndo;

  /// No description provided for @mySignatureClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get mySignatureClear;

  /// No description provided for @settingsSignature.
  ///
  /// In en, this message translates to:
  /// **'Signature'**
  String get settingsSignature;

  /// No description provided for @settingsMySignature.
  ///
  /// In en, this message translates to:
  /// **'My signature'**
  String get settingsMySignature;

  /// No description provided for @settingsSignatureSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get settingsSignatureSaved;

  /// No description provided for @settingsSignatureNone.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get settingsSignatureNone;

  /// No description provided for @settingsSignatureDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete signature'**
  String get settingsSignatureDelete;

  /// No description provided for @settingsSignatureDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Pages you already signed keep their signature.'**
  String get settingsSignatureDeleteBody;

  /// No description provided for @modePhoto.
  ///
  /// In en, this message translates to:
  /// **'Passport photo'**
  String get modePhoto;

  /// No description provided for @photoSheetType.
  ///
  /// In en, this message translates to:
  /// **'Photo sheet'**
  String get photoSheetType;

  /// No description provided for @activityPhotoSheet.
  ///
  /// In en, this message translates to:
  /// **'Photo sheet'**
  String get activityPhotoSheet;

  /// No description provided for @photoTitle.
  ///
  /// In en, this message translates to:
  /// **'Passport photo'**
  String get photoTitle;

  /// No description provided for @photoSize35x45.
  ///
  /// In en, this message translates to:
  /// **'35 × 45 mm'**
  String get photoSize35x45;

  /// No description provided for @photoSize2x2.
  ///
  /// In en, this message translates to:
  /// **'2 × 2 in'**
  String get photoSize2x2;

  /// No description provided for @photoSizeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get photoSizeCustom;

  /// No description provided for @photoCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Photo size'**
  String get photoCustomTitle;

  /// No description provided for @photoWidthMm.
  ///
  /// In en, this message translates to:
  /// **'Width (mm)'**
  String get photoWidthMm;

  /// No description provided for @photoHeightMm.
  ///
  /// In en, this message translates to:
  /// **'Height (mm)'**
  String get photoHeightMm;

  /// No description provided for @photoHint.
  ///
  /// In en, this message translates to:
  /// **'Pinch to zoom · fit the face in the oval'**
  String get photoHint;

  /// No description provided for @photoTopOfHead.
  ///
  /// In en, this message translates to:
  /// **'Top of head'**
  String get photoTopOfHead;

  /// No description provided for @photoChin.
  ///
  /// In en, this message translates to:
  /// **'Chin'**
  String get photoChin;

  /// No description provided for @photoTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get photoTakePhoto;

  /// No description provided for @photoFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get photoFromGallery;

  /// No description provided for @photoSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Print sheet'**
  String get photoSheetTitle;

  /// No description provided for @photoSheetPdfHint.
  ///
  /// In en, this message translates to:
  /// **'To print, exact size'**
  String get photoSheetPdfHint;

  /// No description provided for @photoSheetJpgHint.
  ///
  /// In en, this message translates to:
  /// **'Photo shop · WhatsApp'**
  String get photoSheetJpgHint;

  /// No description provided for @photoPaperA4.
  ///
  /// In en, this message translates to:
  /// **'A4'**
  String get photoPaperA4;

  /// No description provided for @photoPaper4x6.
  ///
  /// In en, this message translates to:
  /// **'4 × 6 in photo paper'**
  String get photoPaper4x6;

  /// No description provided for @photoCopies.
  ///
  /// In en, this message translates to:
  /// **'Photos on sheet'**
  String get photoCopies;

  /// No description provided for @photoCutLines.
  ///
  /// In en, this message translates to:
  /// **'Cut lines'**
  String get photoCutLines;

  /// No description provided for @photoPrintTip.
  ///
  /// In en, this message translates to:
  /// **'Print at 100% / Actual size. Photo shops can print the 4 × 6 sheet on glossy photo paper.'**
  String get photoPrintTip;

  /// No description provided for @photoSharePdf.
  ///
  /// In en, this message translates to:
  /// **'Share PDF'**
  String get photoSharePdf;

  /// No description provided for @photoModeSheet.
  ///
  /// In en, this message translates to:
  /// **'Print sheet'**
  String get photoModeSheet;

  /// No description provided for @photoModeSingle.
  ///
  /// In en, this message translates to:
  /// **'Single photo'**
  String get photoModeSingle;

  /// No description provided for @photoSingleCaption.
  ///
  /// In en, this message translates to:
  /// **'One photo to send or upload'**
  String get photoSingleCaption;

  /// No description provided for @photoDefaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Passport photo – {date}'**
  String photoDefaultTitle(String date);

  /// No description provided for @photoStepCrop.
  ///
  /// In en, this message translates to:
  /// **'Step 1 of 2 · Crop'**
  String get photoStepCrop;

  /// No description provided for @photoStepSheet.
  ///
  /// In en, this message translates to:
  /// **'Step 2 of 2 · {size}'**
  String photoStepSheet(String size);

  /// No description provided for @photoSizeLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo size'**
  String get photoSizeLabel;

  /// No description provided for @photoRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get photoRetake;

  /// No description provided for @photoEnhanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Enhance'**
  String get photoEnhanceLabel;

  /// No description provided for @photoEnhanceOff.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get photoEnhanceOff;

  /// No description provided for @photoEnhanceNatural.
  ///
  /// In en, this message translates to:
  /// **'Natural'**
  String get photoEnhanceNatural;

  /// No description provided for @photoEnhanceOffHint.
  ///
  /// In en, this message translates to:
  /// **'The photo as taken.'**
  String get photoEnhanceOffHint;

  /// No description provided for @photoEnhanceNaturalHint.
  ///
  /// In en, this message translates to:
  /// **'Fixes the colour of the light and the brightness. The face is never retouched.'**
  String get photoEnhanceNaturalHint;

  /// No description provided for @photoNotSeparated.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t separate the background. Try a plain wall and even light.'**
  String get photoNotSeparated;

  /// No description provided for @photoPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get photoPreview;

  /// No description provided for @photoUpTo.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} photos'**
  String photoUpTo(int count);

  /// No description provided for @photoSheetCaption.
  ///
  /// In en, this message translates to:
  /// **'{paper} · {count} photos at real size · dashed = cut lines'**
  String photoSheetCaption(String paper, int count);

  /// No description provided for @photoPaperLabel.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get photoPaperLabel;

  /// No description provided for @homeIdCard.
  ///
  /// In en, this message translates to:
  /// **'ID Card'**
  String get homeIdCard;

  /// No description provided for @folderOffice.
  ///
  /// In en, this message translates to:
  /// **'Office'**
  String get folderOffice;

  /// No description provided for @cameraHintPassport.
  ///
  /// In en, this message translates to:
  /// **'Fit the open data page in the frame'**
  String get cameraHintPassport;

  /// No description provided for @cameraHintPassportPhoto.
  ///
  /// In en, this message translates to:
  /// **'Plain wall behind · face the camera · even light'**
  String get cameraHintPassportPhoto;

  /// No description provided for @cameraHintSignature.
  ///
  /// In en, this message translates to:
  /// **'Sign on white paper · fill the frame'**
  String get cameraHintSignature;

  /// No description provided for @cameraHintExtractText.
  ///
  /// In en, this message translates to:
  /// **'Hold flat · text should fill the frame'**
  String get cameraHintExtractText;

  /// No description provided for @photoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this photo. Take it again.'**
  String get photoLoadFailed;

  /// No description provided for @printImageCaption.
  ///
  /// In en, this message translates to:
  /// **'Image {w} × {h} mm · cards at real size'**
  String printImageCaption(String w, String h);

  /// No description provided for @pickTitleSign.
  ///
  /// In en, this message translates to:
  /// **'Pick a document to sign, or scan a new one'**
  String get pickTitleSign;

  /// No description provided for @pickTitleShrink.
  ///
  /// In en, this message translates to:
  /// **'Pick a document to shrink, or scan a new one'**
  String get pickTitleShrink;

  /// No description provided for @pickTitleText.
  ///
  /// In en, this message translates to:
  /// **'Pick a document to read text from, or scan a new one'**
  String get pickTitleText;

  /// No description provided for @pickScanNew.
  ///
  /// In en, this message translates to:
  /// **'Scan new'**
  String get pickScanNew;

  /// No description provided for @pickFromPhotos.
  ///
  /// In en, this message translates to:
  /// **'From photos'**
  String get pickFromPhotos;

  /// No description provided for @pickOrDocument.
  ///
  /// In en, this message translates to:
  /// **'Or pick a document'**
  String get pickOrDocument;

  /// No description provided for @mySignatureSignHere.
  ///
  /// In en, this message translates to:
  /// **'Sign here'**
  String get mySignatureSignHere;

  /// No description provided for @mySignatureTapToSign.
  ///
  /// In en, this message translates to:
  /// **'Tap to sign'**
  String get mySignatureTapToSign;

  /// No description provided for @cameraFlip.
  ///
  /// In en, this message translates to:
  /// **'Switch camera'**
  String get cameraFlip;

  /// No description provided for @cameraTimerOn.
  ///
  /// In en, this message translates to:
  /// **'3 second timer on'**
  String get cameraTimerOn;

  /// No description provided for @cameraTimerOff.
  ///
  /// In en, this message translates to:
  /// **'3 second timer off'**
  String get cameraTimerOff;

  /// No description provided for @maxSizeNotePhoto200kb.
  ///
  /// In en, this message translates to:
  /// **'Most online forms'**
  String get maxSizeNotePhoto200kb;

  /// No description provided for @maxSizeNotePhoto100kb.
  ///
  /// In en, this message translates to:
  /// **'Common photo limit'**
  String get maxSizeNotePhoto100kb;

  /// No description provided for @maxSizeNotePhoto50kb.
  ///
  /// In en, this message translates to:
  /// **'Strict upload limits'**
  String get maxSizeNotePhoto50kb;

  /// No description provided for @sharePhotoCantFit.
  ///
  /// In en, this message translates to:
  /// **'Can\'t get the photo under {size} and keep it clear. Try a bigger limit.'**
  String sharePhotoCantFit(String size);

  /// No description provided for @photoBackgroundLabel.
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get photoBackgroundLabel;

  /// No description provided for @photoBackgroundOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get photoBackgroundOriginal;

  /// No description provided for @photoBackgroundWhite.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get photoBackgroundWhite;

  /// No description provided for @photoBackgroundOffWhite.
  ///
  /// In en, this message translates to:
  /// **'Off-white'**
  String get photoBackgroundOffWhite;

  /// No description provided for @photoBackgroundLightBlue.
  ///
  /// In en, this message translates to:
  /// **'Light blue'**
  String get photoBackgroundLightBlue;

  /// No description provided for @photoBackgroundSkyBlue.
  ///
  /// In en, this message translates to:
  /// **'Sky blue'**
  String get photoBackgroundSkyBlue;

  /// No description provided for @shareImageSize.
  ///
  /// In en, this message translates to:
  /// **'Image size'**
  String get shareImageSize;

  /// No description provided for @shareImageSizeHint.
  ///
  /// In en, this message translates to:
  /// **'Exact pixels for online forms'**
  String get shareImageSizeHint;

  /// No description provided for @imageSizeFull.
  ///
  /// In en, this message translates to:
  /// **'Full resolution'**
  String get imageSizeFull;

  /// No description provided for @imageSizePrint.
  ///
  /// In en, this message translates to:
  /// **'Print size (300 DPI) · {w} × {h} px'**
  String imageSizePrint(int w, int h);

  /// No description provided for @imageSizePx.
  ///
  /// In en, this message translates to:
  /// **'{w} × {h} px'**
  String imageSizePx(int w, int h);

  /// No description provided for @imageSizeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get imageSizeCustom;

  /// No description provided for @imageSizeWidth.
  ///
  /// In en, this message translates to:
  /// **'Width (px)'**
  String get imageSizeWidth;

  /// No description provided for @imageSizeHeight.
  ///
  /// In en, this message translates to:
  /// **'Height (px)'**
  String get imageSizeHeight;

  /// No description provided for @photoBackgroundDarkBlue.
  ///
  /// In en, this message translates to:
  /// **'Dark blue'**
  String get photoBackgroundDarkBlue;

  /// No description provided for @pdfErrDamaged.
  ///
  /// In en, this message translates to:
  /// **'This PDF can\'t be opened. It may be damaged.'**
  String get pdfErrDamaged;

  /// No description provided for @pdfErrPassword.
  ///
  /// In en, this message translates to:
  /// **'Wrong password. Try again.'**
  String get pdfErrPassword;

  /// No description provided for @pdfErrNotPdf.
  ///
  /// In en, this message translates to:
  /// **'This file isn\'t a PDF.'**
  String get pdfErrNotPdf;

  /// No description provided for @pdfErrNoSpace.
  ///
  /// In en, this message translates to:
  /// **'Not enough space on your phone to save this.'**
  String get pdfErrNoSpace;

  /// No description provided for @pdfErrTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This PDF is too large for this phone.'**
  String get pdfErrTooLarge;

  /// No description provided for @pdfErrNotLocked.
  ///
  /// In en, this message translates to:
  /// **'This PDF isn\'t locked with a password.'**
  String get pdfErrNotLocked;

  /// No description provided for @pdfStopTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop and discard?'**
  String get pdfStopTitle;

  /// No description provided for @pdfStopBody.
  ///
  /// In en, this message translates to:
  /// **'The file being made will be deleted. The original stays as it is.'**
  String get pdfStopBody;

  /// No description provided for @pdfStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get pdfStop;

  /// No description provided for @pdfKeepGoing.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get pdfKeepGoing;

  /// No description provided for @pdfProgressMerging.
  ///
  /// In en, this message translates to:
  /// **'Merging… page {done} of {total}'**
  String pdfProgressMerging(int done, int total);

  /// No description provided for @pdfProgressSplitting.
  ///
  /// In en, this message translates to:
  /// **'Splitting… page {done} of {total}'**
  String pdfProgressSplitting(int done, int total);

  /// No description provided for @pdfProgressSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving… page {done} of {total}'**
  String pdfProgressSaving(int done, int total);

  /// No description provided for @pdfProgressReading.
  ///
  /// In en, this message translates to:
  /// **'Reading page {done} of {total}'**
  String pdfProgressReading(int done, int total);

  /// No description provided for @pdfProgressConverting.
  ///
  /// In en, this message translates to:
  /// **'Converting… page {done} of {total}'**
  String pdfProgressConverting(int done, int total);

  /// No description provided for @pdfProgressSigning.
  ///
  /// In en, this message translates to:
  /// **'Signing… page {done} of {total}'**
  String pdfProgressSigning(int done, int total);

  /// No description provided for @pdfProgressWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get pdfProgressWorking;

  /// No description provided for @pdfProgressOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening…'**
  String get pdfProgressOpening;

  /// No description provided for @pdfLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'This PDF is locked'**
  String get pdfLockedTitle;

  /// No description provided for @pdfLockedBody.
  ///
  /// In en, this message translates to:
  /// **'Type its password to open it.'**
  String get pdfLockedBody;

  /// No description provided for @pdfPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get pdfPasswordHint;

  /// No description provided for @pdfConfirmPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get pdfConfirmPasswordHint;

  /// No description provided for @pdfShowPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get pdfShowPassword;

  /// No description provided for @pdfHidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get pdfHidePassword;

  /// No description provided for @pdfOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get pdfOpen;

  /// No description provided for @pdfPasswordsDontMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords don\'t match'**
  String get pdfPasswordsDontMatch;

  /// No description provided for @pdfPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Use at least 4 characters'**
  String get pdfPasswordTooShort;

  /// No description provided for @pdfPasswordNote.
  ///
  /// In en, this message translates to:
  /// **'Keep it safe: a forgotten password can\'t be recovered.'**
  String get pdfPasswordNote;

  /// No description provided for @pdfAddPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Add password'**
  String get pdfAddPasswordTitle;

  /// No description provided for @pdfAddPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone opening the new file will need this password.'**
  String get pdfAddPasswordBody;

  /// No description provided for @pdfRemovePasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove password'**
  String get pdfRemovePasswordTitle;

  /// No description provided for @pdfRemovePasswordBody.
  ///
  /// In en, this message translates to:
  /// **'Type the current password. An unlocked copy is saved; the original keeps its password.'**
  String get pdfRemovePasswordBody;

  /// No description provided for @pdfSuffixLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get pdfSuffixLocked;

  /// No description provided for @pdfSuffixUnlocked.
  ///
  /// In en, this message translates to:
  /// **'Unlocked'**
  String get pdfSuffixUnlocked;

  /// No description provided for @pdfSuffixSigned.
  ///
  /// In en, this message translates to:
  /// **'Signed'**
  String get pdfSuffixSigned;

  /// No description provided for @pdfSuffixEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get pdfSuffixEdited;

  /// No description provided for @pdfSuffixSplit.
  ///
  /// In en, this message translates to:
  /// **'Split'**
  String get pdfSuffixSplit;

  /// No description provided for @pdfSuffixMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged'**
  String get pdfSuffixMerged;

  /// No description provided for @pdfSuffixReduced.
  ///
  /// In en, this message translates to:
  /// **'Reduced'**
  String get pdfSuffixReduced;

  /// No description provided for @pdfPagesAndSize.
  ///
  /// In en, this message translates to:
  /// **'{pages, plural, =1{1 page} other{{pages} pages}} · {size}'**
  String pdfPagesAndSize(int pages, String size);

  /// No description provided for @pdfPageCount.
  ///
  /// In en, this message translates to:
  /// **'{pages, plural, =1{1 page} other{{pages} pages}}'**
  String pdfPageCount(int pages);

  /// No description provided for @pdfPageCounter.
  ///
  /// In en, this message translates to:
  /// **'{page} / {total}'**
  String pdfPageCounter(int page, int total);

  /// No description provided for @pdfToolPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get pdfToolPages;

  /// No description provided for @pdfToolSign.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get pdfToolSign;

  /// No description provided for @pdfToolTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get pdfToolTools;

  /// No description provided for @pdfSaveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save as copy'**
  String get pdfSaveCopy;

  /// No description provided for @pdfSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get pdfSaved;

  /// No description provided for @pdfSavedSnack.
  ///
  /// In en, this message translates to:
  /// **'Saved to Flash Dox'**
  String get pdfSavedSnack;

  /// No description provided for @pdfSavedView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get pdfSavedView;

  /// No description provided for @pdfSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get pdfSaving;

  /// No description provided for @pdfFileInfo.
  ///
  /// In en, this message translates to:
  /// **'File info'**
  String get pdfFileInfo;

  /// No description provided for @pdfInfoName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get pdfInfoName;

  /// No description provided for @pdfInfoPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get pdfInfoPages;

  /// No description provided for @pdfInfoSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get pdfInfoSize;

  /// No description provided for @pdfInfoPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get pdfInfoPassword;

  /// No description provided for @pdfInfoYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get pdfInfoYes;

  /// No description provided for @pdfInfoNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get pdfInfoNo;

  /// No description provided for @pdfInfoAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get pdfInfoAdded;

  /// No description provided for @pdfMetaImported.
  ///
  /// In en, this message translates to:
  /// **'Imported PDF'**
  String get pdfMetaImported;

  /// No description provided for @pdfMetaMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged PDF'**
  String get pdfMetaMerged;

  /// No description provided for @pdfMetaSplit.
  ///
  /// In en, this message translates to:
  /// **'Split PDF'**
  String get pdfMetaSplit;

  /// No description provided for @pdfMetaPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get pdfMetaPdf;

  /// No description provided for @pdfMetaLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get pdfMetaLocked;

  /// No description provided for @pdfToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'PDF tools'**
  String get pdfToolsTitle;

  /// No description provided for @pdfOpenCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Open a PDF'**
  String get pdfOpenCardTitle;

  /// No description provided for @pdfOpenCardBody.
  ///
  /// In en, this message translates to:
  /// **'From Downloads, WhatsApp, Drive…'**
  String get pdfOpenCardBody;

  /// No description provided for @pdfSectionOrganise.
  ///
  /// In en, this message translates to:
  /// **'Organise'**
  String get pdfSectionOrganise;

  /// No description provided for @pdfSectionProtect.
  ///
  /// In en, this message translates to:
  /// **'Protect & sign'**
  String get pdfSectionProtect;

  /// No description provided for @pdfSectionConvert.
  ///
  /// In en, this message translates to:
  /// **'Convert'**
  String get pdfSectionConvert;

  /// No description provided for @pdfToolMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge PDFs'**
  String get pdfToolMerge;

  /// No description provided for @pdfToolSplit.
  ///
  /// In en, this message translates to:
  /// **'Split'**
  String get pdfToolSplit;

  /// No description provided for @pdfToolPageManager.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get pdfToolPageManager;

  /// No description provided for @pdfToolPageSize.
  ///
  /// In en, this message translates to:
  /// **'Page size'**
  String get pdfToolPageSize;

  /// No description provided for @pdfToolAddPassword.
  ///
  /// In en, this message translates to:
  /// **'Add password'**
  String get pdfToolAddPassword;

  /// No description provided for @pdfToolRemovePassword.
  ///
  /// In en, this message translates to:
  /// **'Remove password'**
  String get pdfToolRemovePassword;

  /// No description provided for @pdfToolSignPdf.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get pdfToolSignPdf;

  /// No description provided for @pdfToolToImages.
  ///
  /// In en, this message translates to:
  /// **'PDF to images'**
  String get pdfToolToImages;

  /// No description provided for @pdfToolToText.
  ///
  /// In en, this message translates to:
  /// **'PDF to text'**
  String get pdfToolToText;

  /// No description provided for @pdfToolImagesToPdf.
  ///
  /// In en, this message translates to:
  /// **'Images to PDF'**
  String get pdfToolImagesToPdf;

  /// No description provided for @pdfToolsFooter.
  ///
  /// In en, this message translates to:
  /// **'Every tool makes a new file. The original PDF is never changed.'**
  String get pdfToolsFooter;

  /// No description provided for @pdfChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF'**
  String get pdfChooseTitle;

  /// v1.4 B11-2: the chooser in multi-select (Merge).
  ///
  /// In en, this message translates to:
  /// **'Choose files to merge'**
  String get pdfChooseFilesTitle;

  /// v1.4 B11-2: the multi-select chooser's button.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Add files} =1{Add 1 file} other{Add {count} files}}'**
  String pdfAddFiles(int count);

  /// No description provided for @pdfTabFlashDox.
  ///
  /// In en, this message translates to:
  /// **'Flash Dox'**
  String get pdfTabFlashDox;

  /// No description provided for @pdfTabPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get pdfTabPhone;

  /// No description provided for @pdfPhoneBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a PDF from Downloads, WhatsApp, Drive or the SD card.'**
  String get pdfPhoneBody;

  /// No description provided for @pdfPhoneButton.
  ///
  /// In en, this message translates to:
  /// **'Choose from phone'**
  String get pdfPhoneButton;

  /// No description provided for @pdfNoDocuments.
  ///
  /// In en, this message translates to:
  /// **'No documents yet'**
  String get pdfNoDocuments;

  /// No description provided for @pdfMakingScanPdf.
  ///
  /// In en, this message translates to:
  /// **'Making the PDF…'**
  String get pdfMakingScanPdf;

  /// No description provided for @mergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge PDFs'**
  String get mergeTitle;

  /// No description provided for @mergeHeader.
  ///
  /// In en, this message translates to:
  /// **'{files, plural, =1{1 file} other{{files} files}} · {pages, plural, =1{1 page} other{{pages} pages}}'**
  String mergeHeader(int files, int pages);

  /// No description provided for @mergeAddPdf.
  ///
  /// In en, this message translates to:
  /// **'Add PDF'**
  String get mergeAddPdf;

  /// No description provided for @mergeAddPhotos.
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get mergeAddPhotos;

  /// No description provided for @mergeFileName.
  ///
  /// In en, this message translates to:
  /// **'New file name'**
  String get mergeFileName;

  /// No description provided for @mergeButton.
  ///
  /// In en, this message translates to:
  /// **'Merge {count, plural, =1{1 file} other{{count} files}}'**
  String mergeButton(int count);

  /// No description provided for @mergeTooFew.
  ///
  /// In en, this message translates to:
  /// **'Add at least 2 files to merge.'**
  String get mergeTooFew;

  /// No description provided for @mergeLimitFiles.
  ///
  /// In en, this message translates to:
  /// **'You can merge up to 30 files at a time.'**
  String get mergeLimitFiles;

  /// No description provided for @mergeLimitPages.
  ///
  /// In en, this message translates to:
  /// **'You can merge up to 1,000 pages at a time.'**
  String get mergeLimitPages;

  /// No description provided for @mergeDone.
  ///
  /// In en, this message translates to:
  /// **'Merged · {pages, plural, =1{1 page} other{{pages} pages}} · {size}'**
  String mergeDone(int pages, String size);

  /// No description provided for @mergePhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get mergePhotos;

  /// No description provided for @mergeRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get mergeRemove;

  /// No description provided for @mergeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add PDFs or photos to merge them into one file.'**
  String get mergeEmpty;

  /// No description provided for @splitTitle.
  ///
  /// In en, this message translates to:
  /// **'Split'**
  String get splitTitle;

  /// No description provided for @splitModePick.
  ///
  /// In en, this message translates to:
  /// **'Pick pages'**
  String get splitModePick;

  /// No description provided for @splitModeEach.
  ///
  /// In en, this message translates to:
  /// **'Every page'**
  String get splitModeEach;

  /// No description provided for @splitModeEvery.
  ///
  /// In en, this message translates to:
  /// **'Every N pages'**
  String get splitModeEvery;

  /// No description provided for @splitHint.
  ///
  /// In en, this message translates to:
  /// **'Type pages like 1-3, 6'**
  String get splitHint;

  /// No description provided for @splitBadPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page} doesn\'t exist ({total} pages)'**
  String splitBadPage(int page, int total);

  /// No description provided for @splitEveryHint.
  ///
  /// In en, this message translates to:
  /// **'every {n} pages → {files, plural, =1{1 file} other{{files} files}}'**
  String splitEveryHint(int n, int files);

  /// No description provided for @splitEachHint.
  ///
  /// In en, this message translates to:
  /// **'Each page becomes its own PDF, in a new folder.'**
  String get splitEachHint;

  /// No description provided for @splitMakePdf.
  ///
  /// In en, this message translates to:
  /// **'Make PDF with {count, plural, =1{1 page} other{{count} pages}}'**
  String splitMakePdf(int count);

  /// No description provided for @splitMakeFiles.
  ///
  /// In en, this message translates to:
  /// **'Make {count} files'**
  String splitMakeFiles(int count);

  /// No description provided for @splitDoneFiles.
  ///
  /// In en, this message translates to:
  /// **'{count} files in “{folder}”'**
  String splitDoneFiles(int count, String folder);

  /// No description provided for @pageSizeTitle.
  ///
  /// In en, this message translates to:
  /// **'Page size'**
  String get pageSizeTitle;

  /// No description provided for @pageSizeA4.
  ///
  /// In en, this message translates to:
  /// **'A4'**
  String get pageSizeA4;

  /// No description provided for @pageSizeLetter.
  ///
  /// In en, this message translates to:
  /// **'Letter'**
  String get pageSizeLetter;

  /// No description provided for @pageSizeLegal.
  ///
  /// In en, this message translates to:
  /// **'Legal'**
  String get pageSizeLegal;

  /// No description provided for @pageSizeFit.
  ///
  /// In en, this message translates to:
  /// **'Fit each page'**
  String get pageSizeFit;

  /// No description provided for @pageSizeFitHint.
  ///
  /// In en, this message translates to:
  /// **'Each page keeps its size; odd crop boxes are removed.'**
  String get pageSizeFitHint;

  /// No description provided for @pageSizeHint.
  ///
  /// In en, this message translates to:
  /// **'Each page is fitted on the new paper with a small margin. Landscape pages stay landscape. Text stays text.'**
  String get pageSizeHint;

  /// No description provided for @pageSizeButton.
  ///
  /// In en, this message translates to:
  /// **'Make PDF'**
  String get pageSizeButton;

  /// No description provided for @pmTitle.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get pmTitle;

  /// No description provided for @pmHeader.
  ///
  /// In en, this message translates to:
  /// **'{pages, plural, =1{1 page} other{{pages} pages}} · {selected} selected'**
  String pmHeader(int pages, int selected);

  /// No description provided for @pmAdd.
  ///
  /// In en, this message translates to:
  /// **'Add pages'**
  String get pmAdd;

  /// No description provided for @pmRotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate'**
  String get pmRotate;

  /// No description provided for @pmCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get pmCopy;

  /// No description provided for @pmSaveImage.
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get pmSaveImage;

  /// No description provided for @pmDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get pmDelete;

  /// No description provided for @pmDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete 1 page?} other{Delete {count} pages?}}'**
  String pmDeleteConfirm(int count);

  /// No description provided for @pmDeleted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page deleted} other{{count} pages deleted}}'**
  String pmDeleted(int count);

  /// No description provided for @pmNeedOne.
  ///
  /// In en, this message translates to:
  /// **'A PDF needs at least 1 page.'**
  String get pmNeedOne;

  /// No description provided for @pmImagesSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 image saved to Gallery} other{{count} images saved to Gallery}}'**
  String pmImagesSaved(int count);

  /// No description provided for @pmAddCamera.
  ///
  /// In en, this message translates to:
  /// **'Scan with camera'**
  String get pmAddCamera;

  /// No description provided for @pmAddPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get pmAddPhotos;

  /// No description provided for @pmAddPdf.
  ///
  /// In en, this message translates to:
  /// **'Another PDF'**
  String get pmAddPdf;

  /// No description provided for @pmDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get pmDiscardTitle;

  /// No description provided for @pmDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Your changes to the pages will be lost.'**
  String get pmDiscardBody;

  /// No description provided for @pmDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get pmDiscard;

  /// No description provided for @pmSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Tap pages to select them. Hold and drag to move.'**
  String get pmSelectHint;

  /// No description provided for @toImagesTitle.
  ///
  /// In en, this message translates to:
  /// **'PDF to images'**
  String get toImagesTitle;

  /// No description provided for @toImagesAll.
  ///
  /// In en, this message translates to:
  /// **'All pages'**
  String get toImagesAll;

  /// No description provided for @toImagesSome.
  ///
  /// In en, this message translates to:
  /// **'Choose pages'**
  String get toImagesSome;

  /// No description provided for @toImagesQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get toImagesQuality;

  /// No description provided for @toImagesStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard · 150 dpi'**
  String get toImagesStandard;

  /// No description provided for @toImagesHigh.
  ///
  /// In en, this message translates to:
  /// **'High · 200 dpi'**
  String get toImagesHigh;

  /// No description provided for @toImagesButton.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Make 1 image} other{Make {count} images}}'**
  String toImagesButton(int count);

  /// No description provided for @toImagesDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 image saved in Flash Dox} other{{count} images saved in Flash Dox}}'**
  String toImagesDone(int count);

  /// No description provided for @toImagesSaveGallery.
  ///
  /// In en, this message translates to:
  /// **'Save to gallery'**
  String get toImagesSaveGallery;

  /// No description provided for @toTextPage.
  ///
  /// In en, this message translates to:
  /// **'— Page {page} —'**
  String toTextPage(int page);

  /// No description provided for @toTextEmpty.
  ///
  /// In en, this message translates to:
  /// **'No text found in this PDF.'**
  String get toTextEmpty;

  /// No description provided for @exportPasswordProtect.
  ///
  /// In en, this message translates to:
  /// **'Password protect'**
  String get exportPasswordProtect;

  /// No description provided for @exportPasswordProtectHint.
  ///
  /// In en, this message translates to:
  /// **'PDF only · asked when opening'**
  String get exportPasswordProtectHint;

  /// No description provided for @homeAllTools.
  ///
  /// In en, this message translates to:
  /// **'All tools'**
  String get homeAllTools;

  /// No description provided for @toolMergePdfs.
  ///
  /// In en, this message translates to:
  /// **'Merge PDFs'**
  String get toolMergePdfs;

  /// No description provided for @badgeNew.
  ///
  /// In en, this message translates to:
  /// **'NEW'**
  String get badgeNew;

  /// No description provided for @viewerEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get viewerEmail;

  /// No description provided for @shareEmailTooLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'Too large for email'**
  String get shareEmailTooLargeTitle;

  /// No description provided for @shareEmailTooLargeBody.
  ///
  /// In en, this message translates to:
  /// **'This PDF is {size}. Most email apps stop at 20–25 MB.'**
  String shareEmailTooLargeBody(String size);

  /// No description provided for @shareEmailTooLargeBodyImages.
  ///
  /// In en, this message translates to:
  /// **'These pictures are {size}. Most email apps stop at 20–25 MB.'**
  String shareEmailTooLargeBodyImages(String size);

  /// No description provided for @shareEmailReduce.
  ///
  /// In en, this message translates to:
  /// **'Reduce and email'**
  String get shareEmailReduce;

  /// No description provided for @shareEmailReduceSub.
  ///
  /// In en, this message translates to:
  /// **'A smaller file, text stays readable'**
  String get shareEmailReduceSub;

  /// No description provided for @shareEmailRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get shareEmailRecommended;

  /// No description provided for @shareEmailFullSize.
  ///
  /// In en, this message translates to:
  /// **'Email at full size'**
  String get shareEmailFullSize;

  /// v1.4 B1-2: no email app opened, so the Share sheet opens with the same files.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open email — choose an app'**
  String get shareEmailFallback;

  /// No description provided for @settingsFeedback.
  ///
  /// In en, this message translates to:
  /// **'Send feedback'**
  String get settingsFeedback;

  /// No description provided for @settingsFeedbackSub.
  ///
  /// In en, this message translates to:
  /// **'Tell us what to fix or add'**
  String get settingsFeedbackSub;

  /// No description provided for @reportPageProblem.
  ///
  /// In en, this message translates to:
  /// **'Report a problem with this page'**
  String get reportPageProblem;

  /// No description provided for @feedbackAttachPage.
  ///
  /// In en, this message translates to:
  /// **'Attach this page'**
  String get feedbackAttachPage;

  /// No description provided for @feedbackNoEmail.
  ///
  /// In en, this message translates to:
  /// **'No email app found on this phone'**
  String get feedbackNoEmail;

  /// No description provided for @testReviewPrompt.
  ///
  /// In en, this message translates to:
  /// **'Show the rating prompt now'**
  String get testReviewPrompt;

  /// v1.4 B2-2: the feature's name (never 'AI Magic'). Camera pill, Home card, Recent meta line.
  ///
  /// In en, this message translates to:
  /// **'Flash Magic'**
  String get magicToggle;

  /// v1.4 B2-2: the camera's Done button while Flash Magic is on (shown as 'Magic ›').
  ///
  /// In en, this message translates to:
  /// **'Magic'**
  String get magicDone;

  /// v1.4 B21-3: under the camera's mode row when the Magic mode is picked (once per session, 3 s).
  ///
  /// In en, this message translates to:
  /// **'Flash Magic: crop, straighten and clean every page for you'**
  String get magicTip;

  /// No description provided for @magicCardLine.
  ///
  /// In en, this message translates to:
  /// **'Let AI scan it for you'**
  String get magicCardLine;

  /// No description provided for @magicStepEdges.
  ///
  /// In en, this message translates to:
  /// **'Finding the page…'**
  String get magicStepEdges;

  /// No description provided for @magicStepStraighten.
  ///
  /// In en, this message translates to:
  /// **'Straightening…'**
  String get magicStepStraighten;

  /// v1.4 B21-2: the magic screen's third stage.
  ///
  /// In en, this message translates to:
  /// **'Cleaning up…'**
  String get magicStepClean;

  /// No description provided for @magicStepPdf.
  ///
  /// In en, this message translates to:
  /// **'Making your PDF…'**
  String get magicStepPdf;

  /// No description provided for @magicSlow.
  ///
  /// In en, this message translates to:
  /// **'Large photo, almost done…'**
  String get magicSlow;

  /// No description provided for @magicShowNow.
  ///
  /// In en, this message translates to:
  /// **'Show pages now'**
  String get magicShowNow;

  /// v1.4 B21-2: the magic screen's counter of finished pages.
  ///
  /// In en, this message translates to:
  /// **'{i} of {n} ready'**
  String magicReady(int i, int n);

  /// No description provided for @magicCheckNotice.
  ///
  /// In en, this message translates to:
  /// **'Page {n} may need a quick look · tap Edit'**
  String magicCheckNotice(int n);

  /// No description provided for @magicSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Flash Magic · {n, plural, =1{1 page} other{{n} pages}}'**
  String magicSubtitle(int n);

  /// No description provided for @detectTestMagic.
  ///
  /// In en, this message translates to:
  /// **'Flash Magic on this phone'**
  String get detectTestMagic;

  /// No description provided for @detectTestMagicSub.
  ///
  /// In en, this message translates to:
  /// **'Skips Remote Config and the rollout (not on low-RAM phones)'**
  String get detectTestMagicSub;

  /// No description provided for @detectTestLabels.
  ///
  /// In en, this message translates to:
  /// **'Save photos for labelling'**
  String get detectTestLabels;

  /// No description provided for @detectTestLabelsSub.
  ///
  /// In en, this message translates to:
  /// **'At Next on Adjust edges: the photo and its final corners to Pictures/Flash Dox/Labels'**
  String get detectTestLabelsSub;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
