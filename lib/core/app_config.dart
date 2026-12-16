/// 全局仓库与发布配置（请替换为你的 GitHub 仓库，例如 'Niekuang/dancihui'）
const String kGithubRepo = 'Niekuang336/Vocab-SRS';

/// 平台包信息不可用时的安全兜底版本号
const String kFallbackAppVersion = '1.0.2';

/// GitHub Releases 最新版本 API 地址
String get kGithubLatestReleaseApi =>
    'https://api.github.com/repos/$kGithubRepo/releases/latest';

/// GitHub Releases 网页兜底地址
String get kGithubReleasesPageUrl =>
    'https://github.com/$kGithubRepo/releases/latest';
