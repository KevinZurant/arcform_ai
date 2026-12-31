import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-codegen typed localization layer supporting English (default) and Chinese.
class AppLocalizations {
  final Locale locale;

  const AppLocalizations(this.locale);

  bool get isZh => locale.languageCode.startsWith('zh');

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('zh'),
  ];

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        const AppLocalizations(Locale('en'));
  }

  String _t(String en, String zh) => isZh ? zh : en;

  // Brand
  String get appName => 'ArcForm';
  String get tagline => _t(
        'AI Basketball Shot Coach',
        'AI 篮球投篮私教',
      );

  // Onboarding
  String get onboardingTitle1 => _t(
        'Break Down Every Shot\nLike a Pro',
        '像职业教练一样\n拆解每一次投篮',
      );
  String get onboardingBody1 => _t(
        'Import any 3–10s clip. Our on-device vision isolates your Set Point, Release, and Follow-Through automatically.',
        '导入 3–10 秒投篮视频，端侧 AI 自动定位举球点、出手瞬间与压腕跟随。',
      );
  String get onboardingTitle2 => _t(
        'Slow-Mo Skeleton HUD\n& Exact Angles',
        '慢动作骨骼 HUD\n精确量化角度',
      );
  String get onboardingBody2 => _t(
        'Scrub frame-by-frame at 0.25x with protractor arcs for your elbow pocket, knee load, and release extension.',
        '支持 0.25x 逐帧拖动，实时叠加肘部、膝盖量角器弧线与躯干垂直参考线。',
      );
  String get onboardingTitle3 => _t(
        'Actionable Fixes &\nShareable Cards',
        '个性化诊断建议\n一键生成高光海报',
      );
  String get onboardingBody3 => _t(
        'Get clear drills tailored to your mechanics and export NBA-style diagnostic cards in one tap.',
        '获取专属改进建议与针对性训练动作，一键导出 NBA 风格诊断图卡分享给球友。',
      );
  String get next => _t('Next', '下一步');
  String get getStarted => _t('Get Started', '开始使用');
  String get tryDemoShot => _t('Try Demo Shot', '体验示例投篮');
  String get skip => _t('Skip', '跳过');

  // Home
  String get homeGreeting => _t('Your Shot Lab', '投篮实验室');
  String get proBadge => _t('PRO', 'PRO');
  String freeLeftBadge(int count) => _t('$count FREE', '剩余 $count 次');
  String get avgFormScore => _t('AVG FORM', '平均动作分');
  String get consistencyLabel => _t('CONSISTENCY', '一致性');
  String get shotsAnalyzed => _t('SHOTS', '已分析');
  String get scoreTrendTitle => _t('FORM SCORE TREND', '动作评分趋势');
  String get recentAnalysesTitle => _t('RECENT BREAKDOWNS', '历史分析记录');
  String get analyzeAShot => _t('Analyze a Shot', '分析一次投篮');
  String get analyzeSubtitle => _t(
        'Pick a clip, film one, or try the demo',
        '导入视频、现场拍摄或体验示例',
      );
  String get pickFromGallery => _t('Import from Gallery', '从相册导入视频');
  String get pickFromGallerySub => _t(
        'Side or 45° angle, 3–10 seconds works best',
        '侧面或 45° 机位，3–10 秒效果最佳',
      );
  String get recordVideo => _t('Record a Shot', '现场拍摄投篮');
  String get recordVideoSub => _t(
        'Keep your full body inside the frame',
        '确保全身完整出现在镜头内',
      );
  String get demoShotOption => _t('Load Built-in Demo Shot', '加载内置示例投篮');
  String get demoShotOptionSub => _t(
        'No quota used · full HUD & AI report preview',
        '不消耗免费次数 · 完整体验骨骼慢放与诊断',
      );
  String get emptyHistoryTitle => _t('No breakdowns yet', '还没有分析记录');
  String get emptyHistoryBody => _t(
        'Analyze your first clip or tap "Try Demo Shot" to see your skeleton HUD and AI coaching report.',
        '导入你的第一段投篮视频，或点击体验内置示例投篮。',
      );
  String get demoTag => _t('DEMO', '示例');
  String get analyzingVideo => _t('Analyzing your shot...', '正在分析你的投篮...');
  String get importingVideo => _t(
        'Importing video from Photos...',
        '正在读取视频，请稍候...',
      );
  String get importingVideoHint => _t(
        'Large or iCloud clips may take a few seconds.',
        '大文件或 iCloud 视频可能需要几秒钟。',
      );
  String get stageExtracting => _t('Extracting video frames...', '正在抽取视频帧...');
  String get stageDetecting => _t('Tracking pose landmarks...', '正在识别人体骨骼...');
  String get stageAnalyzing => _t('Finding key shooting phases...', '正在定位关键出手帧...');
  String get stageReporting => _t('Generating coach report...', '正在生成私教报告...');
  String get cancel => _t('Cancel', '取消');
  String get ok => _t('OK', '确定');
  String get close => _t('Close', '关闭');
  String get analysisFailedTitle => _t('Analysis Unavailable', '无法完成分析');

  // Analysis Detail
  String get analysisTitle => _t('Shot Breakdown', '投篮拆解报告');
  String get phaseSetPoint => _t('SET POINT', '举球点');
  String get phaseRelease => _t('RELEASE', '出手瞬间');
  String get phaseFollowThrough => _t('FOLLOW-THROUGH', '压腕跟随');
  String get phaseLive => _t('PLAYBACK', '回放中');
  String get phasePreShot => _t('PRE-SHOT', '准备 / 跑动');
  String get phasePostShot => _t('POST-SHOT', '出手后');
  String get phaseShotMotion => _t('SHOT MOTION', '投篮动作');
  String get shotWindowLabel => _t('Shot Window', '投篮区间');
  String get loopShotOnly => _t('Loop Shot', '只看投篮');
  String get fullClipLabel => _t('Full Clip', '完整视频');
  String get setShort => _t('SET', '举球');
  String get relShort => _t('REL', '出手');
  String get ftShort => _t('FT', '跟随');
  String get hudOn => _t('HUD ON', '骨骼开');
  String get hudOff => _t('HUD OFF', '骨骼关');
  String get ghostOn => _t('GHOST ON', '虚影开');
  String get ghostOff => _t('GHOST OFF', '虚影关');
  String get arcOn => _t('ARC ON', '弧线开');
  String get arcOff => _t('ARC OFF', '弧线关');
  String get launchArcLabel => _t('ARC', '弧度');
  String get estArcTag => _t('EST.', '估算');
  String get shareCard => _t('Share Card', '分享海报');
  String get exportSlowMoVideo => _t('Export Slow-Mo Video', '导出慢放短视频');
  String get posterCardButton => _t('Poster Card', '诊断海报');
  String get lockedFixesTitle => _t(
        'Unlock Priority Fixes & Custom Drills',
        '解锁重点改进建议与专属训练',
      );
  String get lockedFixesBody => _t(
        'See the exact adjustments hurting your arc plus two targeted drills tailored to your release.',
        '查看影响你命中率的关键问题，以及量身定制的针对性训练方案。',
      );
  String get unlockWithTrial => _t(
        'Start 3-Day Free Trial',
        '开启 3 天免费试用',
      );
  String get aiCoachReport => _t('AI COACH REPORT', 'AI 私教诊断');
  String get localCoachBadge => _t('ON-DEVICE COACH', '本地规则教练');
  String get geminiCoachBadge => _t('CLOUD AI COACH', '云端 AI 私教');
  String get metricSetElbow => _t('Set Elbow', '举球肘角');
  String get metricReleaseExt => _t('Release Ext.', '出手伸展');
  String get metricKneeLoad => _t('Knee Load', '屈膝蓄力');
  String get metricTorsoLean => _t('Torso Lean', '躯干倾角');
  String get proStyleMatchBadge => _t('PRO STYLE MATCH', '职业球风匹配');
  String get matchPercentLabel => _t('MATCH', '匹配度');
  String unlockToReach(int percent) => _t(
        'Unlock $percent%+',
        '冲击 $percent%+',
      );
  String get switchGhostTitle => _t(
        'COMPARE ARCHETYPE GHOST',
        '切换投篮模版虚影对比',
      );
  String get proUnlockGhostsHint => _t(
        'PRO unlocks all 6',
        'Pro 解锁全部 6 套',
      );
  String get exportHighlightCta => _t(
        'Export Broadcast Reel',
        '一键生成高光大片',
      );
  String get archetypeDisclaimer => _t(
        'Biomechanical style blueprints inspired by modern shooting mechanics — not affiliated with any league or player.',
        '基于现代投篮生物力学构建的原创风格模版，与任何联盟或球员无商业关联。',
      );
  String get axisSetPocket => _t('Set Pocket', '举球口袋');
  String get axisRelease => _t('Release', '出手伸展');
  String get axisKneeDrive => _t('Knee Drive', '屈膝蓄力');
  String get axisTempo => _t('Tempo', '出手节奏');
  String get tempoFastUnit => _t('ms', 'ms');
  String get targetLabel => _t('Ideal', '标准');
  String get notVisible => _t('N/A', '未入镜');
  String get strengthsTitle => _t('STRENGTHS', '动作亮点');
  String get fixesTitle => _t('PRIORITY FIXES', '重点改进');
  String get drillsTitle => _t('RECOMMENDED DRILLS', '推荐训练');
  String get markResultTitle => _t('Shot Result (Optional)', '投篮结果（可选）');
  String get made => _t('Made', '命中');
  String get missed => _t('Missed', '打铁');
  String get deleteShot => _t('Delete Analysis', '删除该记录');
  String get deleteShotConfirm => _t(
        'Remove this shot analysis from your local history?',
        '确定要从本地记录中删除这次分析吗？',
      );
  String get delete => _t('Delete', '删除');
  String get shotNotFound => _t('Analysis not found.', '未找到该分析记录。');
  String get backHome => _t('Back Home', '返回首页');

  // Share Card
  String get shareCardTitle => _t('Diagnostic Poster', '诊断海报预览');
  String get saveToPhotos => _t('Save to Photos', '保存到相册');
  String get shareNow => _t('Share', '立即分享');
  String get savedToPhotos => _t('Saved to Photos!', '已保存到相册！');
  String get saveFailed => _t('Could not save image.', '保存图片失败。');
  String get cardWatermark => _t('Analyzed with ArcForm AI', '由 ArcForm AI 生成');
  String get shareText => _t(
        'Just broke down my jump shot with ArcForm AI!',
        '刚用 ArcForm AI 拆解了我的投篮动作！',
      );

  // Video Export Sheet
  String get exportVideoTitle => _t('3-Beat Broadcast Reel', '导出 3 段式广播级大片');
  String get exportVideoSubtitle => _t(
        '9:16 vertical MP4 · arc, release freeze-frame & end-card',
        '9:16 竖屏 MP4 · 发光弧线 + 出手定格 + 结尾战绩卡',
      );
  String get reelThemeTitle => _t('VISUAL THEME', '视觉主题皮肤');
  String get proHdBadge => _t('HD 720p', '高清 720p');
  String get includeGhostLabel => _t('Include Pro Form Ghost', '叠加职业标准虚影');
  String get includeGhostSub => _t(
        'Cyan reference skeleton with live elbow delta',
        '叠加青色标准出手骨骼并实时显示角度差值',
      );
  String get includeArcLabel => _t('Include Glowing Shot Arc', '叠加发光投篮弧线');
  String get includeArcSub => _t(
        'Broadcast parabolic ball trail with launch angle callout',
        '转播级发光抛物线轨迹与出手仰角标注',
      );
  String get includeSwishLabel => _t('SWISH ✓ Made Stamp', '叠加空心命中 SWISH ✓ 徽章');
  String get includeSwishSub => _t(
        'Celebration stamp after follow-through & on end-card',
        '球进后与结尾战绩卡展示高光命中印章',
      );
  String get includeAudioLabel => _t('Keep Original Audio', '保留原视频环境音');
  String get includeAudioSub => _t(
        'Retain court sound and swish audio in exported MP4',
        '保留球场原声与清脆刷网声',
      );
  String get highArcLabel => _t('HIGH ARC', '高弧线');
  String get watermarkIncludedNote => _t(
        'Free export: 540p with subtle ArcForm watermark.',
        '免费版导出：540p 含底部精简 ArcForm 水印。',
      );
  String get watermarkFreeNote => _t(
        'Pro active — watermark-free HD 720p export unlocked.',
        '已开通 Pro — 无水印高清 720p 导出已启用。',
      );
  String get removeWithPro => _t('Remove', '去水印');
  String get generateHighlightBtn => _t(
        'Generate Slow-Mo MP4',
        '生成慢放高光视频',
      );
  String get exportStageExtracting => _t('Extracting shot clip...', '正在截取投篮片段...');
  String get exportStageCompositing => _t('Compositing HUD frames...', '正在合成骨骼画面...');
  String get exportStageEncoding => _t('Encoding H.264 MP4...', '正在编码生成 MP4...');
  String get exportReady => _t(
        'Highlight clip ready to save or post!',
        '高光慢放视频已生成，可立即保存或分享！',
      );
  String get saveVideoToPhotos => _t('Save Video', '保存视频');
  String get videoSavedToPhotos => _t('Video saved to Photos!', '视频已保存到相册！');
  String get exportWebNotice => _t(
        'MP4 highlight encoding runs on Android and iOS devices. In Chrome preview, you can export the static Poster Card instead.',
        'MP4 慢放视频编码需在 Android 或 iOS 真机运行；浏览器预览可先导出静态诊断海报。',
      );

  // Paywall
  String get paywallTitle => _t('Unlock ArcForm Pro', '解锁 ArcForm Pro');
  String get paywallSubtitle => _t(
        'Broadcast-grade reels, pro style ghosts & synced comparisons.',
        '广播级高光大片、全部球风虚影与同步分屏进化对比。',
      );
  String get paywallFeature1 => _t(
        'Watermark-free HD 720p reels & all 3 visual themes',
        '无水印高清 720p 大片导出 + 全部 3 套主题皮肤',
      );
  String get paywallFeature2 => _t(
        'All 6 pro shooting-style archetype ghosts',
        '解锁全部 6 套职业投篮风格虚影自由切换对比',
      );
  String get paywallFeature3 => _t(
        'Synced Before / After split-screen playback',
        '双视频出手帧对齐 · 前后同步分屏对比',
      );
  String get paywallFeature4 => _t(
        'Unlimited breakdowns & Cloud Vision AI Coach',
        '无限次视频分析 + 云端多模态 AI 私教',
      );
  String get bestValue => _t('BEST VALUE · 3-DAY FREE TRIAL', '最超值 · 3 天免费试用');
  String get annualPlan => _t('Annual Pro', '年度会员');
  String get annualPrice => _t('\$29.99 / year', '\$29.99 / 年');
  String get annualBreakdown => _t('Just \$2.50 / month', '折合 \$2.50 / 月');
  String get monthlyPlan => _t('Weekly Pro', '周度体验');
  String get monthlyPrice => _t('\$4.99 / week', '\$4.99 / 周');
  String get monthlyBreakdown => _t('Cancel anytime', '随时可取消');
  String get startFreeTrial => _t('Start 3-Day Free Trial', '开启 3 天免费试用');
  String get continueMonthly => _t('Continue Weekly', '订阅周度体验');
  String get restorePurchases => _t('Restore Purchases', '恢复购买');
  String get restoredSuccess => _t('Purchases restored!', '已恢复 Pro 权益！');
  String get restoredNone => _t('No active subscription found.', '未找到有效订阅记录。');
  String get proActiveBanner => _t('ArcForm Pro is active', 'ArcForm Pro 已激活');
  String get devPaywallNote => _t(
        'MVP preview mode: tapping subscribe activates Pro locally. Connect RevenueCat before App Store release.',
        'MVP 预览模式：点击订阅将在本地模拟激活 Pro，上架前接入 RevenueCat。',
      );
  String get subscriptionLegal => _t(
        'Subscriptions auto-renew unless cancelled at least 24 hours before the end of the current period. Manage anytime in your store account settings.',
        '订阅将自动续期，如需取消请在当期结束前至少 24 小时在商店账户设置中关闭。',
      );
  String get termsOfUse => _t('Terms of Use', '使用条款');
  String get privacyPolicy => _t('Privacy Policy', '隐私政策');

  // Settings
  String get settingsTitle => _t('Settings', '设置');
  String get sectionTraining => _t('TRAINING', '训练偏好');
  String get shootingHandLabel => _t('Shooting Hand', '投篮手');
  String get rightHand => _t('Right', '右手');
  String get leftHand => _t('Left', '左手');
  String get languageLabel => _t('Language', '界面语言');
  String get langSystem => _t('System', '跟随系统');
  String get sectionAiEngine => _t('AI COACH ENGINE', 'AI 教练引擎');
  String get aiEngineLocal => _t('Local Biomechanics Coach (Active)', '本地生物力学引擎（当前启用）');
  String get aiEngineCloud => _t('Cloud AI Coach (Configured)', '云端 AI 教练（已配置）');
  String get supabaseUrlLabel => _t('Supabase Project URL (Optional)', 'Supabase 项目地址（可选）');
  String get supabaseUrlHint => _t(
        'https://your-ref.supabase.co',
        'https://your-ref.supabase.co',
      );
  String get supabaseUrlHelper => _t(
        'Leave blank to stay completely offline. Never enter a model API key in the app.',
        '留空则完全使用本地离线引擎。请勿在客户端填写模型 API Key。',
      );
  String get save => _t('Save', '保存');
  String get saved => _t('Saved', '已保存');
  String get testConnection => _t('Test Connection', '测试连接');
  String get testingConnection => _t('Testing...', '测试中...');
  String get connectionSuccess => _t('Cloud AI connected!', '云端 AI 连接成功！');
  String get connectionFailed => _t('Connection failed', '连接失败');
  String get enterUrlFirst => _t(
        'Please enter your Supabase Project URL first.',
        '请先填写 Supabase 项目地址。',
      );
  String get sectionSubscription => _t('SUBSCRIPTION', '订阅状态');
  String get managePro => _t('ArcForm Pro Plan', 'ArcForm Pro 方案');
  String get resetDemoPro => _t('Reset Quota (Dev)', '重置额度（调试）');
  String get sectionData => _t('DATA & PRIVACY', '数据与隐私');
  String get clearAllData => _t('Clear All Local Data', '清除全部本地数据');
  String get clearAllDataSub => _t(
        'Removes all saved analyses and preferences from this device',
        '删除本机保存的所有分析记录与设置',
      );
  String get clearAllConfirmTitle => _t('Clear all local data?', '确定清除全部数据？');
  String get clearAllConfirmBody => _t(
        'This action cannot be undone. All shot breakdowns stored on this device will be deleted.',
        '此操作不可恢复，本机所有投篮分析记录将被删除。',
      );
  String get dataCleared => _t('All local data cleared.', '本地数据已清除。');
  String get legalPlaceholderNote => _t(
        'Replace placeholder URLs with your hosted HTTPS policy pages before App Store submission.',
        '提交 App Store 审核前，请将此处替换为正式托管的 HTTPS 隐私政策与条款链接。',
      );
  String get compareButton => _t('Compare', '分屏对比');
  String get compareTitle => _t('Before / After Compare', '前后同步分屏对比');
  String get beforeLabel => _t('BEFORE', '对比前');
  String get afterLabel => _t('AFTER', '对比后');
  String get syncToRelease => _t('0.0s REL', '对齐出手');
  String get pickShotTitle => _t('Select Shot', '选择对比投篮');
  String get needTwoShots => _t(
        'Analyze at least 2 shots to unlock split-screen comparison.',
        '至少分析 2 次投篮后即可开启同步分屏对比。',
      );
  String get deltaTitle => _t('PROGRESS DELTAS (AFTER − BEFORE)', '动作变化对比（后 − 前）');
  String get archetypeShiftLabel => _t('STYLE MATCH SHIFT', '球风匹配变化');
  String get formScoreLabel => _t('Score', '动作分');
  String get versionLabel => _t('Version', '版本');
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'zh';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
