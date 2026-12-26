# ArcForm iOS 免费侧载真机测试指南（Windows + 无 Mac）

无需购买 Mac，也无需先花 \$99 开通 Apple Developer 账号，通过 **GitHub Actions 云端打包未签名 `.ipa` → Windows 用 Sideloadly 签名安装到 iPhone** 即可真机实测全功能（相册选视频、切帧、ML Kit 姿态检测、慢放 HUD、海报保存）。

---

## 第 1 步：推送项目到 GitHub 仓库

1. 在 GitHub 新建一个仓库（例如 `arcform_ai`）。
   - **免费额度提示**：
     - **Public（公开）仓库**：GitHub Actions macOS 构建**免费不限分钟数**（但代码可见，请确保仓库内无任何密钥；目前项目已确认零密钥）。
     - **Private（私有）仓库**：免费账号每月有 2,000 分钟 Linux 额度，**macOS 构建按 10 倍计费（约 200 分钟/月）**，足够每月打十几次真机包。
2. 在 PowerShell 执行（替换为你自己的仓库地址）：
   ```powershell
   cd d:\zurant\arcform_ai
   git add .
   git commit -m "feat: initial ArcForm AI MVP with native frame extractors"
   git remote add origin https://github.com/<你的用户名>/arcform_ai.git
   git push -u origin main
   ```

---

## 第 2 步：一键触发云端 macOS 打包 `.ipa`

1. 打开 GitHub 仓库页面 → 点击顶部 **Actions**。
2. 在左侧选择 **ArcForm CI** → 点击右侧 **Run workflow** → 保持分支 `main` → 再点绿色 **Run workflow**。
3. 等待约 5–10 分钟，看到 `analyze-and-test` 和 `ios-sideload-ipa` 都变成绿色对勾。
4. 点进这次运行记录，拉到页面最底部 **Artifacts**，点击下载 **`ArcForm-unsigned-ipa`**，解压得到 `ArcForm-unsigned.ipa`。

> 已预先在 [ios/Podfile](../ios/Podfile) 与 `project.pbxproj` 中将 iOS 部署目标升至 **`15.5`**（匹配 `google_mlkit_pose_detection: 0.13.0` 要求），云端构建无需手动调整 Xcode。

---

## 第 3 步：Windows 用 Sideloadly 免费签名并装进 iPhone

1. 安装 Apple 官方驱动（**不要从 Microsoft Store 安装**，改用官网独立安装包）：
   - iTunes（Windows 64-bit）：https://www.apple.com/itunes/download/win64
   - iCloud（可选，仅 Wi-Fi 自动续签需要）
2. 下载并安装 **Sideloadly**：https://sideloadly.io/
3. 用数据线将 iPhone 连接电脑，在手机上点击 **信任此电脑**。
4. 打开 Sideloadly：
   - **IPA**：拖入刚才解压的 `ArcForm-unsigned.ipa`。
   - **iDevice**：确认识别到你的 iPhone。
   - **Apple ID**：输入你的普通免费 Apple ID（建议也可以用小号，Sideloadly 会提示输入密码/双重验证码进行本地签名）。
   - **高级选项**（可选）：确保未改错 Bundle ID（免费签名的默认行为会自动加上你的开发者后缀避免冲突）。
5. 点击 **Start**，等待显示 `Done.`，iPhone 桌面即出现 **ArcForm** 图标。

---

## 第 4 步：iPhone 首次打开设置

1. **信任证书**：`设置 → 通用 → VPN 与设备管理 → 开发者 App → 你的 Apple ID → 信任`。
2. **开启开发者模式（iOS 16+ 必须）**：`设置 → 隐私与安全性 → 开发者模式 → 开启` 并重启手机。
3. 打开 **ArcForm**，先点 **Try Demo Shot** 体验完整界面，再导入一段 3–10 秒侧面投篮视频实测真实切帧 + ML Kit 骨骼识别！

---

## 常见问题与注意事项

- **7 天过期**：免费 Apple ID 签名的 App 有效期为 7 天。到期后只要电脑开着 Sideloadly 连同一 Wi-Fi（或插线点 Start）即可覆盖续签，**本地分析记录不会丢失**。
- **数量限制**：免费 Apple ID 最多同时安装 3 个侧载 App。
- **准备正式上架时**：切换到 Apple Developer 账号（\$99/年）+ Codemagic 自动推 TestFlight，即可彻底告别 7 天续签并直接提交 App Store 审核。
