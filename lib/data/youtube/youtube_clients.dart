import 'dart:convert';

/// Ported from Melo (`YouTubeClients.kt`), whose client list follows Resona / yt-dlp-android.
/// InnerTube identities tried in order to resolve a playable audio stream without a Google account.
const String kWebApiKey = 'AIzaSyBxBKQJuo74WabUNbeoX_ITdp9ddrUcVzg';

enum YouTubeClient {
  visionOs(
    clientName: 'VISIONOS',
    clientNumber: '101',
    clientVersion: '0.1',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
    extraFields: <String, dynamic>{
      'osName': 'visionOS',
      'osVersion': '1.3.21O771',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice14,1',
    },
    usePlaybackContext: true,
  ),
  androidVr(
    clientName: 'ANDROID_VR',
    clientNumber: '28',
    clientVersion: '1.65.10',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    androidSdkVersion: 32,
    extraFields: <String, dynamic>{
      'osName': 'Android',
      'osVersion': '12L',
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
    },
    usePlaybackContext: true,
  ),
  android(
    clientName: 'ANDROID',
    clientNumber: '3',
    clientVersion: '21.02.35',
    userAgent: 'com.google.android.youtube/21.02.35 (Linux; U; Android 11) gzip',
    androidSdkVersion: 30,
    extraFields: <String, dynamic>{
      'osName': 'Android',
      'osVersion': '11',
    },
    usePlaybackContext: true,
  ),
  tvHtml5SimplyEmbedded(
    clientName: 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
    clientNumber: '85',
    clientVersion: '2.0',
    userAgent:
        'Mozilla/5.0 (SMART-TV; LINUX; Tizen 6.0) AppleWebKit/538.1 (KHTML, like Gecko) Version/6.0 TV Safari/538.1',
    usePlaybackContext: true,
    embedded: true,
  ),
  ios(
    clientName: 'IOS',
    clientNumber: '5',
    clientVersion: '21.02.3',
    userAgent:
        'com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    extraFields: <String, dynamic>{
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
    },
    usePlaybackContext: true,
  ),
  mweb(
    clientName: 'MWEB',
    clientNumber: '2',
    clientVersion: '2.20260115.01.00',
    userAgent:
        'Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)',
    apiKey: kWebApiKey,
  ),
  web(
    clientName: 'WEB',
    clientNumber: '1',
    clientVersion: '2.20260114.08.00',
    userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    extraFields: <String, dynamic>{
      'originalUrl': 'https://www.youtube.com',
      'platform': 'DESKTOP',
      'utcOffsetMinutes': 0,
    },
    apiKey: kWebApiKey,
    usePlaybackContext: true,
    sendsSignatureTimestamp: true,
  );

  const YouTubeClient({
    required this.clientName,
    required this.clientNumber,
    required this.clientVersion,
    required this.userAgent,
    this.androidSdkVersion,
    this.extraFields = const <String, dynamic>{},
    this.apiKey,
    this.usePlaybackContext = false,
    this.sendsSignatureTimestamp = false,
    this.embedded = false,
  });

  final String clientName;
  final String clientNumber;
  final String clientVersion;
  final String userAgent;
  final int? androidSdkVersion;
  final Map<String, dynamic> extraFields;
  final String? apiKey;
  final bool usePlaybackContext;
  final bool sendsSignatureTimestamp;
  final bool embedded;

  // Constant uppercase aliases matching Kotlin enum names for callers using either style
  static const YouTubeClient VISIONOS = YouTubeClient.visionOs;
  static const YouTubeClient ANDROID_VR = YouTubeClient.androidVr;
  static const YouTubeClient ANDROID = YouTubeClient.android;
  static const YouTubeClient TVHTML5_SIMPLY_EMBEDDED =
      YouTubeClient.tvHtml5SimplyEmbedded;
  static const YouTubeClient IOS = YouTubeClient.ios;
  static const YouTubeClient MWEB = YouTubeClient.mweb;
  static const YouTubeClient WEB = YouTubeClient.web;
  static const String WEB_API_KEY = kWebApiKey;

  String get playerUrl {
    final keyParam = apiKey != null ? '&key=$apiKey' : '';
    return 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false$keyParam';
  }

  Map<String, dynamic> playerBodyMap({
    required String videoId,
    int? signatureTimestamp,
    String? visitorData,
  }) {
    final client = <String, dynamic>{
      'clientName': clientName,
      'clientVersion': clientVersion,
      'userAgent': userAgent,
      'hl': 'en',
      'gl': 'US',
      ...extraFields,
    };
    if (androidSdkVersion != null) {
      client['androidSdkVersion'] = androidSdkVersion;
    }
    if (visitorData != null && visitorData.isNotEmpty) {
      client['visitorData'] = visitorData;
    }

    final body = <String, dynamic>{
      'context': <String, dynamic>{'client': client},
      'videoId': videoId,
      'racyCheckOk': true,
      'contentCheckOk': true,
    };

    if (embedded) {
      body['thirdParty'] = <String, dynamic>{
        'embedUrl': 'https://www.youtube.com/watch?v=$videoId',
      };
    }

    if (usePlaybackContext) {
      final playback = <String, dynamic>{
        'html5Preference': 'HTML5_PREF_WANTS',
      };
      if (sendsSignatureTimestamp && signatureTimestamp != null) {
        playback['signatureTimestamp'] = signatureTimestamp;
      }
      body['playbackContext'] = <String, dynamic>{
        'contentPlaybackContext': playback,
      };
    }
    return body;
  }

  String playerBody(
    String videoId, [
    int? signatureTimestamp,
    String? visitorData,
  ]) {
    return jsonEncode(
      playerBodyMap(
        videoId: videoId,
        signatureTimestamp: signatureTimestamp,
        visitorData: visitorData,
      ),
    );
  }

  Map<String, String> requestHeaders({String? visitorData}) {
    return <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': userAgent,
      'X-YouTube-Client-Name': clientNumber,
      'X-YouTube-Client-Version': clientVersion,
      'Origin': 'https://www.youtube.com',
      'Referer': 'https://www.youtube.com/',
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
    };
  }
}
