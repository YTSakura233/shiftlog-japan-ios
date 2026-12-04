const translations = {
  zh: {
    skip: "跳到主要内容", brand: "勤记", menu: "打开菜单", navFeatures: "功能", navPrivacy: "隐私", navScreens: "界面", navDownload: "下载",
    eyebrow: "为在日本和中国大陆工作的你而做", heroTitle: "多份工作，<br>一本清楚的账。", heroLead: "把班次、工资和每周工时，安心放在一个地方。为留学生、兼职和排班工作者设计，支持日本和中国大陆的节假日与工资规则。",
    iosSmall: "iPhone 版", iosSoon: "即将上线", learnMore: "了解它能做什么", trustLocal: "数据本地保存", trustLanguages: "简・繁・日・英四语", trustNoAccount: "无需注册账号",
    nextShift: "下一次班次", shiftExample: "餐厅 · 周五 11:00", weekHours: "本周工时", heroFoot: "从下一次上班，到月底到账，都心里有数。",
    manifestoKicker: "为什么做它", manifestoTitle: "生活已经够复杂。<br>工作记录不该也是。", manifestoBody: "一份在餐厅，一份在便利店；计划班次、实际工时、深夜加薪、交通费和到账金额常常散落各处。勤记把这些信息放回你自己手里，用熟悉的语言，清楚地呈现。",
    featuresKicker: "核心功能", featuresTitle: "真正理解多份工作的管理方式", featuresIntro: "不只是记录时间，也帮你看懂收入、核对工资，并在接近自设工时上限时提前提醒。",
    f1Title: "所有班次，一眼看清", f1Body: "月、周、日、年视图自由切换，多份工作用颜色区分。跨日班次、重复排班和多段休息都能准确记录。",
    f2Title: "工资怎么算，明明白白", f2Body: "按日、周、月或工资周期估算，分开显示基本工资、深夜与法定加班加成、节假日加成、交通费和扣减；交通费可设每月上限或定期券，币种也能随时选择。", estimated: "本月计划预计",
    f3Title: "工时上限，提前留意", f3Body: "把多份工作的工时合并计算，按你自己的许可条件设置每周上限、提醒阈值和连续 7 天辅助检查；接近上限时还会发本地通知提醒。", weekProgress: "本周进度", riskNote: "接近你设置的每周工时上限",
    f4Title: "重要资料，留在身边", f4Body: "工资单、合同和排班表可保存在 App 私有空间。设备端文字识别把排班表截图变成待确认班次，把工资单数字填进对应栏目，文件不会发往服务器。",
    privacyKicker: "隐私，不是附加选项", privacyTitle: "你的工作与工资，<br>只属于你。", privacyBody: "核心功能不发起网络请求，不要求注册，不内置云同步、广告、分析或追踪。只有你主动点击时，GitHub 与官网才会在浏览器中打开。", privacyLink: "阅读隐私说明",
    p1Title: "本地优先", p1Body: "离线也能完整使用", p2Title: "无需账号", p2Body: "打开 App 就能开始", p3Title: "无行为追踪", p3Body: "不建立广告画像", p4Title: "可选隐私锁", p4Body: "Face ID 或设备密码保护",
    screensKicker: "真实 App 界面", screensTitle: "复杂的事，也可以很清楚", screensIntro: "沿用 iPhone 熟悉的交互方式，让信息密度与使用负担保持平衡。",
    screen1: "日历与下一班", screen2: "班次与即时估算", screen3: "收入统计", screen4: "工资与加成规则", screen5: "工时规则设置", dragHint: "横向滑动查看更多 · 点击放大",
    languageKicker: "语言和币种，由你决定", languageTitle: "简体中文 · 繁體中文<br>日本語 · English", languageBody: "App 界面支持四种语言，并可搜索选择常用及更多 ISO 币种。修改后，工资、收入、日历详情和 PDF 月报都会使用新币种显示；已有金额不会被擅自按汇率换算。",
    downloadKicker: "开发进度", downloadTitle: "把每一份努力，认真记下来。", downloadBody: "iPhone 版正在为首次发布做准备。Android 版已列入正式开发计划。", iosPreparing: "首发准备中", soonBadge: "即将上线", androidDeveloping: "正在开发", planBadge: "开发计划",
    footerNote: "记录、估算与风险提醒工具，不构成法律、税务或行政建议。", footerPrivacy: "隐私说明", footerSupport: "支持与帮助", footerGithub: "GitHub", madeFor: "为在日本和中国大陆的生活与工作而做。",
    updatesKicker: "Ver. 27.0.0 新增", updatesTitle: "上下班更快，<br>全年收入也心里有数。", updatesIntro: "这一版把每天最常做的事缩短到一步，并把一年的收入放到同一张表里看。所有新功能同样离线运行。",
    u1Title: "一键打卡与实时活动", u1Body: "首页一键上下班，自动记下实际时间。进行中的班次显示在锁屏和灵动岛，也可以从控制中心或快捷指令打卡。", u2Title: "年收入与扶养门槛",
    u2Body: "汇总今年已收入和已排班的收入并预测全年，对照社保、住民税、扶养扣除等常见门槛，每项都注明出处。", u3Title: "排班表截图导入", u3Body: "选一张店里排班表的截图，在本机识别出日期和时间，逐条核对后保存。与已有班次重叠的不会被保存。",
    u4Title: "主屏小组件", u4Body: "不打开 App 也能看到下一班和本周工时，计算方式与首页一致，长期休假期间同样按近 7 天显示。", u5Title: "换机直接恢复",
    u5Body: "在新手机第一次打开时，就能选择之前导出的备份，恢复全部工作、班次和工资记录，跳过初始设置。", u6Title: "大屏与无障碍", u6Body: "宽屏下日历和收入分成两栏；超大字号自动改为竖排，状态颜色在白底上更易读，VoiceOver 可读出完整信息。",
    screen6: "年收入门槛",
    regionsKicker: "Ver. 27.1.0 新增", regionsTitle: "现在也支持<br>中国大陆。", regionsIntro: "在日本之外，勤记加入了中国大陆的节假日、加班工资和最低工资规则，面向排班和兼职工作者，也面向来华留学生。规则资料随 App 打包，同样离线运行。", r1Title: "选择工作地区", r1Body: "在初始设置或“我的 › 工时规则 › 工作地区”中选择日本或中国大陆。节假日、加班工资、最低工资、年收入门槛和扣款项目随之切换，已有记录和金额不会被修改或换算。", r2Title: "节假日与调休", r2Body: "法定节假日在设备上计算，并内置国务院办公厅公布的 2024–2027 年放假调休安排，日历上直接标出“休”和“班”。", r3Title: "法定加班工资", r3Body: "开启后按劳动法第四十四条估算：每天超过 8 小时或每周超过 40 小时的部分按 150%，休息日 200%，法定节假日 300%。休息日可以按国家作息。", r4Title: "各省最低工资", r4Body: "收录人社部公布的 31 个省级地区及深圳的最低工资标准（截至 2026 年 10 月 1 日），按你选择的档位提示时薪是否低于小时最低工资。", r5Title: "个税门槛与工资单", r5Body: "对照 6 万元基本减除费用，以及年收入超过 12 万元时可能需要办理的年度汇算；记录工资时可分项填写个税、社保和住房公积金，也能识别中文工资单。", r6Title: "学生与兼职的工时上限", r6Body: "按用途给出每周上限默认值：非全日制 24 小时，在校学生和来华留学生 8 小时。你可以随时按自己的情况修改。", screen7: "中国大陆节假日与调休", screen8: "省份与最低工资档位"
  },
  ja: {
    skip: "メインコンテンツへ", brand: "勤记", menu: "メニューを開く", navFeatures: "機能", navPrivacy: "プライバシー", navScreens: "画面", navDownload: "ダウンロード",
    eyebrow: "日本と中国本土で働くあなたのために", heroTitle: "複数の仕事を、<br>ひとつの見通しへ。", heroLead: "シフト、給与、週の労働時間を、安心してひとつの場所に。留学生、アルバイト、シフト勤務の人のために設計し、日本と中国本土の祝日と給与のルールに対応しています。",
    iosSmall: "iPhone 版", iosSoon: "近日公開", learnMore: "できることを見る", trustLocal: "データは端末に保存", trustLanguages: "簡・繁・日・英の4言語", trustNoAccount: "アカウント登録不要",
    nextShift: "次のシフト", shiftExample: "レストラン · 金曜 11:00", weekHours: "今週の時間", heroFoot: "次のシフトから月末の入金まで、すっきり把握。",
    manifestoKicker: "つくった理由", manifestoTitle: "暮らしは、もう十分複雑。<br>仕事の記録まで複雑にしない。", manifestoBody: "飲食店とコンビニ。予定、実績、深夜手当、交通費、振込額は別々になりがちです。勤记はその情報をあなたの手元に戻し、慣れた言葉で分かりやすく整理します。",
    featuresKicker: "主な機能", featuresTitle: "複数の仕事を、本当に分かりやすく", featuresIntro: "時間の記録だけでなく、収入の把握、給与の照合、自分で設定した上限への接近も知らせます。",
    f1Title: "すべてのシフトを、ひと目で", f1Body: "月・週・日・年表示を切り替え、仕事ごとに色分け。日をまたぐシフト、繰り返し、複数の休憩も正確に記録できます。",
    f2Title: "給与の内訳を、明快に", f2Body: "日・週・月・給与期間で見積もり、基本給、深夜・法定時間外の割増、祝日割増、交通費、控除を分けて表示。交通費は月の上限や定期券にも対応し、通貨もいつでも選べます。", estimated: "今月の予定見込",
    f3Title: "上限に近づく前に気づく", f3Body: "複数の仕事の時間を合算し、自分の許可条件に合わせて週の上限、注意値、連続7日間の確認を設定できます。上限に近づくとローカル通知でお知らせします。", weekProgress: "今週の進捗", riskNote: "設定した週の上限に近づいています",
    f4Title: "大切な書類を、手元に", f4Body: "給与明細、契約書、シフト表をアプリのプライベート領域に保存。端末内の文字認識でシフト表のスクリーンショットを確認待ちのシフトに、給与明細の数字を各項目に入力します。ファイルはサーバーへ送りません。",
    privacyKicker: "プライバシーは標準機能", privacyTitle: "仕事と給与の情報は、<br>あなただけのもの。", privacyBody: "主要機能は通信を行わず、登録、クラウド同期、広告、分析、追跡を内蔵しません。GitHub と公式サイトはユーザーが押したときだけブラウザで開きます。", privacyLink: "プライバシーについて",
    p1Title: "ローカル優先", p1Body: "オフラインでも使える", p2Title: "アカウント不要", p2Body: "すぐに始められる", p3Title: "行動追跡なし", p3Body: "広告プロファイルを作らない", p4Title: "任意のロック", p4Body: "Face ID／端末パスコード",
    screensKicker: "実際のアプリ画面", screensTitle: "複雑なことも、すっきりと", screensIntro: "iPhoneで慣れた操作を活かし、情報量と使いやすさのバランスを整えています。",
    screen1: "カレンダーと次のシフト", screen2: "シフト編集と見積もり", screen3: "収入の集計", screen4: "給与と割増のルール", screen5: "労働時間のルール", dragHint: "横にスワイプ · タップで拡大",
    languageKicker: "言語も通貨も、自分に合わせて", languageTitle: "簡体中文 · 繁體中文<br>日本語 · English", languageBody: "4つの表示言語に加え、一般的な通貨やその他の ISO 通貨を検索して選択できます。給与、収入、カレンダー詳細、PDF月報の表示が切り替わります。既存の金額を為替換算することはありません。",
    downloadKicker: "開発状況", downloadTitle: "ひとつひとつの頑張りを、丁寧に記録。", downloadBody: "iPhone版は初回リリースに向けて準備中です。Android版も正式な開発計画に含まれています。", iosPreparing: "公開準備中", soonBadge: "近日公開", androidDeveloping: "開発中", planBadge: "開発予定",
    footerNote: "記録・見積もり・リスク通知のためのツールであり、法律・税務・行政上の助言ではありません。", footerPrivacy: "プライバシー", footerSupport: "サポート", footerGithub: "GitHub", madeFor: "日本と中国本土での暮らしと仕事のために。",
    updatesKicker: "Ver. 27.0.0 の新機能", updatesTitle: "出退勤はもっと速く、<br>年収の見通しもひと目で。", updatesIntro: "毎日よく使う操作をワンステップにまとめ、1年分の収入をひとつの画面で確認できるようにしました。新機能もすべてオフラインで動きます。",
    u1Title: "ワンタップ打刻とライブアクティビティ", u1Body: "ホーム画面からワンタップで出退勤し、実績時間を自動で記録。勤務中のシフトはロック画面とダイナミックアイランドに表示され、コントロールセンターやショートカットからも打刻できます。", u2Title: "年収と扶養の壁",
    u2Body: "今年の収入とシフト済みの収入を合計して年間を予測し、社会保険・住民税・扶養控除などの主な壁と比較。各項目に出典を記載しています。", u3Title: "シフト表の取り込み", u3Body: "お店のシフト表のスクリーンショットを選ぶと、端末内で日付と時間を読み取り、1件ずつ確認して保存できます。既存のシフトと重なるものは保存されません。",
    u4Title: "ホーム画面ウィジェット", u4Body: "アプリを開かなくても次のシフトと今週の時間を確認できます。計算方法はホーム画面と同じで、長期休暇中は直近7日間で表示します。", u5Title: "機種変更もそのまま復元",
    u5Body: "新しいiPhoneで初めて開いたときに、書き出したバックアップを選ぶだけで仕事・シフト・給与の記録をすべて復元し、初期設定を省略できます。", u6Title: "大画面とアクセシビリティ", u6Body: "画面が広いとカレンダーと収入を2列で表示。最大の文字サイズでは縦並びに切り替わり、状態の色は白地でも読みやすく、VoiceOverは内容をすべて読み上げます。",
    screen6: "年収の壁",
    regionsKicker: "Ver. 27.1.0 の新機能", regionsTitle: "中国本土にも<br>対応しました。", regionsIntro: "日本に加えて、中国本土の祝日、残業代、最低賃金のルールを収録しました。シフト勤務やアルバイトの人にも、中国で学ぶ留学生にも。資料はアプリに同梱され、オフラインで動きます。", r1Title: "勤務地域を選ぶ", r1Body: "初回設定または「マイページ → 勤務時間ルール → 勤務地域」で日本か中国本土を選びます。祝日、残業代、最低賃金、年収の基準、控除項目が切り替わり、既存の記録や金額が変更・換算されることはありません。", r2Title: "祝日と振替出勤", r2Body: "法定の祝日は端末上で計算し、国務院弁公庁が発表した2024〜2027年の休日振替を収録。カレンダーに「休」（休み）と「班」（振替出勤日）を表示します。", r3Title: "法定の残業代", r3Body: "オンにすると労働法第44条に沿って見積もります。1日8時間または週40時間を超える分は150%、休日は200%、法定祝日は300%。休日は国の勤務カレンダーに合わせることもできます。", r4Title: "各省の最低賃金", r4Body: "人力資源社会保障部が公表した31の省級地域と深圳の基準（2026年10月1日時点）を収録。選んだ区分の時間当たり最低賃金を時給が下回っていないかを知らせます。", r5Title: "個人所得税の基準と給与明細", r5Body: "基礎控除の年6万元と、年収12万元を超えると必要になる場合がある年度確定申告（年度汇算）を目安に比較。給与の記録では個人所得税、社会保険、住宅積立金を分けて入力でき、中国語の給与明細も読み取れます。", r6Title: "学生とアルバイトの上限", r6Body: "働き方に合わせて週の上限の初期値を設定します。非全日制は24時間、在学中の学生と留学生は8時間。自分の条件に合わせていつでも変えられます。", screen7: "中国本土の祝日と振替", screen8: "省と最低賃金の区分"
  },
  en: {
    skip: "Skip to main content", brand: "勤记", menu: "Open menu", navFeatures: "Features", navPrivacy: "Privacy", navScreens: "Screens", navDownload: "Get the app",
    eyebrow: "Made for your working life in Japan and mainland China", heroTitle: "More than one job.<br>One clear picture.", heroLead: "Keep shifts, pay, and weekly hours together with confidence. Designed for students, part-timers, and shift workers, with holiday and pay rules for Japan and mainland China.",
    iosSmall: "For iPhone", iosSoon: "Coming soon", learnMore: "See what it can do", trustLocal: "Data stays local", trustLanguages: "Four interface languages", trustNoAccount: "No account required",
    nextShift: "Next shift", shiftExample: "Restaurant · Fri 11:00", weekHours: "This week", heroFoot: "From your next shift to payday, know where you stand.",
    manifestoKicker: "Why we made it", manifestoTitle: "Life is complex enough.<br>Tracking work shouldn't be.", manifestoBody: "A restaurant job, a convenience-store shift—planned hours, actual time, night premiums, transit costs, and deposits often live in different places. 勤记 puts that information back in your hands, clearly and in familiar language.",
    featuresKicker: "Core features", featuresTitle: "Built around the reality of multiple jobs", featuresIntro: "It goes beyond time tracking to explain earnings, reconcile pay, and warn you before you approach your own weekly limit.",
    f1Title: "Every shift at a glance", f1Body: "Switch between month, week, day, and year views, with a color for each job. Overnight shifts, repeats, and multiple breaks are all handled accurately.",
    f2Title: "Understand every amount", f2Body: "Estimate by day, week, month, or pay period. See base pay, night and statutory overtime premiums, holiday premiums, travel costs, and deductions separately. Travel costs can follow a monthly cap or a commuter pass, and you can choose any currency.", estimated: "Planned this month",
    f3Title: "See the limit before you reach it", f3Body: "Combine hours across all jobs and set weekly limits, warning thresholds, and a rolling seven-day check around your own permission conditions. A local notification lets you know when you get close.", weekProgress: "This week", riskNote: "Approaching your weekly limit",
    f4Title: "Keep important documents close", f4Body: "Store payslips, contracts, and schedules in the app's private space. On-device text recognition turns a schedule screenshot into shifts for you to confirm and fills payslip amounts into the right fields, without sending files to a server.",
    privacyKicker: "Privacy is not an add-on", privacyTitle: "Your work and pay<br>belong to you.", privacyBody: "Core features make no network requests and include no sign-up, cloud sync, ads, analytics, or tracking. GitHub and the website open in the browser only when you tap them.", privacyLink: "Read our privacy note",
    p1Title: "Local first", p1Body: "Works fully offline", p2Title: "No account", p2Body: "Open and get started", p3Title: "No tracking", p3Body: "No advertising profile", p4Title: "Optional privacy lock", p4Body: "Face ID or device passcode",
    screensKicker: "Real app screens", screensTitle: "Complex things, made clear", screensIntro: "Familiar iPhone patterns keep rich information easy to understand and comfortable to use.",
    screen1: "Calendar & next shift", screen2: "Shift editor & estimate", screen3: "Earnings", screen4: "Pay & premium rules", screen5: "Hour limit settings", dragHint: "Swipe for more · Tap to enlarge",
    languageKicker: "Your language and currency", languageTitle: "Simplified · Traditional Chinese<br>Japanese · English", languageBody: "Use one of four interface languages and search common or additional ISO currencies. Your choice updates pay, earnings, calendar details, and monthly PDF reports without exchange-rate conversion of existing amounts.",
    downloadKicker: "Development status", downloadTitle: "Give every hour of effort a clear record.", downloadBody: "The iPhone version is preparing for its first release. Android is officially on the product roadmap.", iosPreparing: "Preparing for launch", soonBadge: "Coming soon", androidDeveloping: "In development", planBadge: "On the roadmap",
    footerNote: "A tool for records, estimates, and risk reminders—not legal, tax, or administrative advice.", footerPrivacy: "Privacy", footerSupport: "Support", footerGithub: "GitHub", madeFor: "Made for life and work in Japan and mainland China.",
    updatesKicker: "New in Ver. 27.0.0", updatesTitle: "Clock in faster.<br>See your whole year of income.", updatesIntro: "This release turns the things you do every day into a single step and puts a full year of income on one screen. Every new feature still works offline.",
    u1Title: "One-tap clock-in and Live Activity", u1Body: "Clock in and out from the home screen and the actual time is recorded for you. The shift in progress shows on the Lock Screen and in the Dynamic Island, and you can also clock in from Control Center or Shortcuts.", u2Title: "Annual income thresholds",
    u2Body: "Adds up what you have earned and what is already scheduled this year, projects the full year, and compares it with common thresholds for social insurance, resident tax, and dependent deductions, each with its source.", u3Title: "Import a schedule screenshot", u3Body: "Pick a screenshot of your shop's schedule and the dates and times are read on your iPhone. Check each one, then save. Anything that overlaps a saved shift is left out.",
    u4Title: "Home Screen widget", u4Body: "See your next shift and this week's hours without opening the app. Hours are counted the same way as on the home screen, including the rolling seven days during long breaks.", u5Title: "Restore on a new phone",
    u5Body: "The first time you open the app on a new iPhone, pick a backup you exported earlier to bring back every job, shift, and pay record and skip setup.", u6Title: "Large screens and accessibility", u6Body: "On wide screens the calendar and earnings use two columns. At the largest text sizes, rows stack vertically, status colors stay readable on white, and VoiceOver reads the full details.",
    screen6: "Income thresholds",
    regionsKicker: "New in Ver. 27.1.0", regionsTitle: "Now for<br>mainland China too.", regionsIntro: "Alongside Japan, 勤记 now knows mainland China's public holidays, overtime pay, and minimum wages. It's built for shift workers and part-timers, and for international students in China. The rules ship with the app and work offline.", r1Title: "Choose your work region", r1Body: "Pick Japan or mainland China during setup or under Me → Work-hour rules → Work region. Holidays, overtime pay, minimum wages, income thresholds, and deduction items switch over, and existing records and amounts are never changed or converted.", r2Title: "Holidays and make-up workdays", r2Body: "Statutory holidays are calculated on your device, and the State Council's holiday arrangements for 2024–2027 are built in. The calendar marks days off (休) and make-up workdays (班).", r3Title: "Statutory overtime pay", r3Body: "Turn it on to estimate pay under Article 44 of the Labour Law: 150% for hours beyond 8 a day or 40 a week, 200% on rest days, and 300% on statutory holidays. Rest days can follow the national calendar.", r4Title: "Minimum wage by province", r4Body: "Includes the standards published by the Ministry of Human Resources and Social Security for 31 provincial regions and Shenzhen (as of October 1, 2026), and tells you when an hourly rate falls below your band's hourly minimum.", r5Title: "Income tax thresholds and payslips", r5Body: "Compares your income with the 60,000-yuan basic deduction and the 120,000-yuan level above which an annual tax reconciliation may be required. Record income tax, social insurance, and housing fund separately, and scan Chinese payslips.", r6Title: "Limits for students and part-timers", r6Body: "Suggests a weekly limit for how you work: 24 hours for part-time hourly work and 8 hours for students and international students. Change it anytime to fit your own situation.", screen7: "Mainland China holidays", screen8: "Province & minimum wage band"
  }
};

const languageNames = { zh: "zh-CN", ja: "ja-JP", en: "en" };
const titleMap = { zh: "勤记 · 排班、工时与收入记录", ja: "勤记 · シフトと給与を明快に", en: "勤记 · Work and pay, clearly" };

function setLanguage(language) {
  const lang = translations[language] ? language : "zh";
  document.documentElement.lang = languageNames[lang];
  document.title = titleMap[lang];
  document.querySelectorAll("[data-i18n]").forEach((element) => {
    const value = translations[lang][element.dataset.i18n];
    if (value !== undefined) element.innerHTML = value;
  });
  document.querySelectorAll("[data-lang]").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.lang === lang));
  });
  try { localStorage.setItem("shiftlog-language", lang); } catch (_) {}
}

document.querySelectorAll("[data-lang]").forEach((button) => button.addEventListener("click", () => setLanguage(button.dataset.lang)));

let initialLanguage = "zh";
try {
  initialLanguage = localStorage.getItem("shiftlog-language") || (navigator.language.startsWith("ja") ? "ja" : navigator.language.startsWith("en") ? "en" : "zh");
} catch (_) {}
setLanguage(initialLanguage);

const header = document.querySelector("[data-header]");
const toggle = document.querySelector("[data-nav-toggle]");
const nav = document.querySelector("[data-nav]");
const closeNav = () => {
  nav?.classList.remove("is-open");
  toggle?.setAttribute("aria-expanded", "false");
  document.body.classList.remove("nav-open");
};

toggle?.addEventListener("click", () => {
  const open = toggle.getAttribute("aria-expanded") !== "true";
  toggle.setAttribute("aria-expanded", String(open));
  nav.classList.toggle("is-open", open);
  document.body.classList.toggle("nav-open", open);
});
nav?.querySelectorAll("a").forEach((link) => link.addEventListener("click", closeNav));
const updateHeader = () => header?.classList.toggle("scrolled", window.scrollY > 20);
updateHeader();
window.addEventListener("scroll", updateHeader, { passive: true });
window.addEventListener("resize", () => { if (window.innerWidth > 980) closeNav(); }, { passive: true });

const revealObserver = "IntersectionObserver" in window ? new IntersectionObserver((entries) => {
  entries.forEach((entry) => {
    if (entry.isIntersecting) {
      entry.target.classList.add("is-visible");
      revealObserver.unobserve(entry.target);
    }
  });
}, { threshold: 0.12 }) : null;
document.querySelectorAll(".reveal").forEach((element) => revealObserver ? revealObserver.observe(element) : element.classList.add("is-visible"));

const dialog = document.querySelector("[data-image-dialog]");
const dialogImage = dialog?.querySelector("img");
document.querySelectorAll("[data-image]").forEach((button) => button.addEventListener("click", () => {
  dialogImage.src = button.dataset.image;
  dialogImage.alt = button.dataset.alt || "App screenshot";
  dialog.showModal();
}));
document.querySelector("[data-dialog-close]")?.addEventListener("click", () => dialog.close());
dialog?.addEventListener("click", (event) => { if (event.target === dialog) dialog.close(); });
document.querySelector("[data-year]").textContent = new Date().getFullYear();
