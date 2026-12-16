/// Web: the preview reads its options from the page URL instead.
Future<Map<String, String>> previewParameters() async =>
    Uri.base.queryParameters;
