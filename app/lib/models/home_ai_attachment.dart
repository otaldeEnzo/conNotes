class HomeAiAttachment {
  final String id;
  final String name;
  final String? filePath;
  final String? base64Data;
  final bool isPdf;

  const HomeAiAttachment({
    required this.id,
    required this.name,
    this.filePath,
    this.base64Data,
    this.isPdf = false,
  });

  bool get isImage => !isPdf;
}
