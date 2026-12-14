import '../models/word.dart';

/// 内置初始词库：32 个高频考研 / 雅思 / 六级核心词汇（真实、准确、含双语例句与词根助记）
const List<Word> kSeedWords = [
  Word(
    spelling: 'ubiquitous',
    phonetic: '/juːˈbɪkwɪtəs/',
    phoneticUk: '/juːˈbɪkwɪtəs/',
    meaning: '无处不在的，普遍存在的',
    partOfSpeech: 'adj.',
    freq: 3800,
    cefr: 'C2',
    collins: 2,
    definitions: [
      WordDefinition(
        partOfSpeech: 'adj.',
        posPercent: 100,
        cefr: 'C2',
        meanings: ['无处不在的，随处可见的', '普遍存在的'],
      ),
    ],
    derivatives: ['ubiquity', 'ubiquitously'],
    synonyms: ['omnipresent', 'pervasive', 'universal'],
    antonyms: ['rare', 'scarce'],
    examples: [
      WordExample(
        en: 'Smartphones have become ubiquitous in modern daily life.',
        zh: '智能手机在现代日常生活中已变得无处不在。',
      ),
      WordExample(
        en: 'Coffee shops are ubiquitous along the busy commercial avenue.',
        zh: '沿着繁忙的商业大道，咖啡馆随处可见。',
      ),
    ],
    etymology: '来自拉丁语 ubique（到处，处处）+ -ous（形容词后缀）',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'ephemeral',
    phonetic: '/ɪˈfemərəl/',
    phoneticUk: '/ɪˈfemərəl/',
    meaning: '短暂的，转瞬即逝的',
    partOfSpeech: 'adj.',
    freq: 5200,
    cefr: 'C2',
    collins: 1,
    definitions: [
      WordDefinition(
        partOfSpeech: 'adj.',
        posPercent: 95,
        cefr: 'C2',
        meanings: ['短暂的，转瞬即逝的', '朝生暮死的'],
      ),
      WordDefinition(
        partOfSpeech: 'n.',
        posPercent: 5,
        meanings: ['短命事物，蜉蝣'],
      ),
    ],
    derivatives: ['ephemerally', 'ephemerality'],
    synonyms: ['transient', 'fleeting', 'short-lived'],
    antonyms: ['permanent', 'enduring', 'eternal'],
    examples: [
      WordExample(
        en: 'Fame in the age of social media is often ephemeral.',
        zh: '社交媒体时代的名声往往转瞬即逝。',
      ),
      WordExample(
        en: 'Autumn blossoms offer an ephemeral beauty before winter arrives.',
        zh: '秋花在寒冬来临前展现出短暂的美。',
      ),
    ],
    etymology: 'epi-（在…之上）+ hemera（一天）→ 只持续一天的 → 转瞬即逝的',
    tags: ['IELTS', 'GRE', '考研'],
  ),
  Word(
    spelling: 'pragmatic',
    phonetic: '/præɡˈmætɪk/',
    phoneticUk: '/præɡˈmætɪk/',
    meaning: '务实的，讲求实效的',
    partOfSpeech: 'adj.',
    freq: 2900,
    cefr: 'C1',
    collins: 3,
    definitions: [
      WordDefinition(
        partOfSpeech: 'adj.',
        posPercent: 100,
        cefr: 'C1',
        meanings: ['务实的，实用主义的', '讲求实效的'],
      ),
    ],
    derivatives: ['pragmatism', 'pragmatist', 'pragmatically'],
    synonyms: ['practical', 'realistic', 'sensible'],
    antonyms: ['idealistic', 'impractical'],
    examples: [
      WordExample(
        en: 'We need a pragmatic approach to solve the urban traffic crisis.',
        zh: '我们需要一种务实的方法来解决城市交通危机。',
      ),
    ],
    etymology: 'pragma（事务、行动）+ -tic → 重视实际行动与效果的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'mitigate',
    phonetic: '/ˈmɪtɪɡeɪt/',
    phoneticUk: '/ˈmɪtɪɡeɪt/',
    meaning: '减轻，缓和，缓解',
    partOfSpeech: 'v.',
    freq: 2400,
    cefr: 'C1',
    collins: 3,
    definitions: [
      WordDefinition(
        partOfSpeech: 'v.',
        posPercent: 100,
        cefr: 'C1',
        meanings: ['减轻，缓和，缓解（危害、痛苦等）'],
      ),
    ],
    exchanges: {
      '过去式': 'mitigated',
      '过去分词': 'mitigated',
      '现在分词': 'mitigating',
      '第三人称单数': 'mitigates',
    },
    derivatives: ['mitigation', 'mitigating', 'unmitigated'],
    synonyms: ['alleviate', 'ease', 'lessen'],
    antonyms: ['aggravate', 'exacerbate', 'intensify'],
    examples: [
      WordExample(
        en: 'Planting trees along highways helps mitigate noise and air pollution.',
        zh: '在高速公路旁植树有助于减轻噪音与空气污染。',
      ),
      WordExample(
        en: 'Emergency funds were released to mitigate the impact of the flood.',
        zh: '应急资金已发放，以缓解洪水带来的冲击。',
      ),
    ],
    etymology: 'miti-（温和、柔软）+ -gate（使…）→ 使变温和 → 减轻、缓和',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'resilient',
    phonetic: '/rɪˈzɪliənt/',
    phoneticUk: '/rɪˈzɪliənt/',
    meaning: '有韧性的，能迅速恢复的',
    partOfSpeech: 'adj.',
    freq: 2100,
    cefr: 'C1',
    collins: 3,
    definitions: [
      WordDefinition(
        partOfSpeech: 'adj.',
        posPercent: 100,
        cefr: 'C1',
        meanings: ['有韧性的，适应力强的', '能迅速恢复的，有弹性的'],
      ),
    ],
    derivatives: ['resilience', 'resiliency', 'resiliently'],
    synonyms: ['tough', 'adaptable', 'flexible'],
    antonyms: ['fragile', 'vulnerable', 'brittle'],
    examples: [
      WordExample(
        en: 'Local communities proved remarkably resilient after the storm.',
        zh: '风暴过后，当地社区展现出了惊人的恢复韧性。',
      ),
    ],
    etymology: 're-（回）+ silire（跳）→ 弹回来的 → 有弹性的、有韧性的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'ambiguous',
    phonetic: '/æmˈbɪɡjuəs/',
    meaning: '模棱两可的，含糊不清的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'The wording of the contract clause remained deliberately ambiguous.',
        zh: '该合同条款的措辞被刻意保持得模棱两可。',
      ),
    ],
    etymology: 'ambi-（两边、周围）+ agere（驱使、引导）→ 可往两边理解的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'scrutinize',
    phonetic: '/ˈskruːtənaɪz/',
    meaning: '仔细审查，详尽核查',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Auditors scrutinized every financial transaction over the past year.',
        zh: '审计人员仔细审查了过去一年的每一笔财务交易。',
      ),
    ],
    etymology: 'scruta（碎物、旧物）→ 翻检细枝末节 → 仔细审查',
    tags: ['IELTS', '考研'],
  ),
  Word(
    spelling: 'unprecedented',
    phonetic: '/ʌnˈpresɪdentɪd/',
    meaning: '史无前例的，空前的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Artificial intelligence is advancing at an unprecedented pace.',
        zh: '人工智能正以前所未有的速度推进。',
      ),
    ],
    etymology: 'un-（无）+ precedent（先例）+ -ed → 没有先例的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'deteriorate',
    phonetic: '/dɪˈtɪəriəreɪt/',
    meaning: '恶化，变坏，退化',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Without proper maintenance, the bridge structure will deteriorate rapidly.',
        zh: '若缺乏妥善维护，桥梁结构将迅速恶化。',
      ),
    ],
    etymology: 'deterior（更差的）+ -ate（动词后缀）→ 变得更差 → 恶化',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'bolster',
    phonetic: '/ˈbəʊlstə(r)/',
    meaning: '增强，支持，巩固',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Strong export figures helped bolster investor confidence.',
        zh: '强劲的出口数据有助于提振投资者信心。',
      ),
    ],
    etymology: '原意为“长枕、垫枕”，引申为在下方垫稳、支撑、巩固',
    tags: ['IELTS', '考研'],
  ),
  Word(
    spelling: 'paradigm',
    phonetic: '/ˈpærədaɪm/',
    meaning: '范式，典范，思维模式',
    partOfSpeech: 'n.',
    examples: [
      WordExample(
        en: 'Mobile computing triggered a major paradigm shift in software design.',
        zh: '移动计算引发了软件设计领域的重大范式转变。',
      ),
    ],
    etymology: 'para-（在旁边）+ deiknynai（展示）→ 放在旁边供参照的典范',
    tags: ['IELTS', '考研', 'GRE'],
  ),
  Word(
    spelling: 'alleviate',
    phonetic: '/əˈliːvieɪt/',
    meaning: '减轻（痛苦、负担或问题），缓解',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'New subway lines were built to alleviate rush-hour congestion.',
        zh: '新建地铁线路旨在缓解高峰时段的交通拥堵。',
      ),
    ],
    etymology: 'al-（向）+ levis（轻的）+ -ate → 使变轻 → 缓解',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'meticulous',
    phonetic: '/məˈtɪkjələs/',
    meaning: '一丝不苟的，极其细心的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Archiving ancient manuscripts requires meticulous attention to detail.',
        zh: '归档古代手稿需要对细节一丝不苟的关注。',
      ),
    ],
    etymology: 'metus（敬畏、担心出错）+ -culous → 生怕出错而无比细心的',
    tags: ['IELTS', '考研', 'GRE'],
  ),
  Word(
    spelling: 'proliferate',
    phonetic: '/prəˈlɪfəreɪt/',
    meaning: '激增，迅速繁殖，扩散',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Short-video platforms have proliferated over the last decade.',
        zh: '短视频平台在过去十年间激增。',
      ),
    ],
    etymology: 'proles（后代、子嗣）+ ferre（带来、产生）→ 大量繁衍激增',
    tags: ['IELTS', '考研'],
  ),
  Word(
    spelling: 'indispensable',
    phonetic: '/ˌɪndɪˈspensəbl/',
    meaning: '不可或缺的，必不可少的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Clean drinking water is indispensable to human survival.',
        zh: '洁净的饮用水对人类生存是不可或缺的。',
      ),
    ],
    etymology: 'in-（不）+ dispense（免除、省却）+ -able → 不能省却的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'conspicuous',
    phonetic: '/kənˈspɪkjuəs/',
    meaning: '显眼的，引人注目的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Warning signs must be placed in a conspicuous location.',
        zh: '警示标志必须放置在显眼的位置。',
      ),
    ],
    etymology: 'con-（完全）+ specere（看）+ -ous → 一眼就能看清的 → 显眼的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'plausible',
    phonetic: '/ˈplɔːzəbl/',
    meaning: '看似合理的，似乎可信的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Researchers offered a plausible explanation for the anomaly.',
        zh: '研究人员为这一异常现象提出了一个看似合理的解释。',
      ),
    ],
    etymology: 'plaudere（鼓掌）+ -ible → 值得鼓掌认可的 → 合乎情理的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'jeopardize',
    phonetic: '/ˈdʒepədaɪz/',
    meaning: '危及，损害，使陷入险境',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Chronic sleep deprivation can jeopardize long-term memory retention.',
        zh: '长期睡眠不足会损害长期记忆留存。',
      ),
    ],
    etymology: 'jeopardy（危险）+ -ize（使…）→ 使面临危险',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'corroborate',
    phonetic: '/kəˈrɒbəreɪt/',
    meaning: '证实，佐证，支持（某种说法）',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Independent experiments corroborated the team’s initial hypothesis.',
        zh: '独立实验证实了该团队最初的假设。',
      ),
    ],
    etymology: 'cor-（共同）+ robur（力量、橡木）+ -ate → 增强说服力 → 佐证',
    tags: ['IELTS', 'GRE', '考研'],
  ),
  Word(
    spelling: 'eloquent',
    phonetic: '/ˈeləkwənt/',
    meaning: '雄辩的，有说服力的，流利的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'She delivered an eloquent speech advocating environmental conservation.',
        zh: '她发表了一场倡导环境保护的雄辩演讲。',
      ),
    ],
    etymology: 'e-（出）+ loqui（说）+ -ent → 能说出来的、口才出众的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'exacerbate',
    phonetic: '/ɪɡˈzæsəbeɪt/',
    meaning: '加剧，使恶化，激怒',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Prolonged drought will further exacerbate regional food shortages.',
        zh: '持续干旱将进一步加剧区域性粮食短缺。',
      ),
    ],
    etymology: 'ex-（完全）+ acerbus（苦涩、尖刻）+ -ate → 使更尖锐严重 → 加剧',
    tags: ['IELTS', 'GRE', '考研'],
  ),
  Word(
    spelling: 'intrinsic',
    phonetic: '/ɪnˈtrɪnzɪk/',
    meaning: '固有的，内在的，本质的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Curiosity is an intrinsic motivation for lifelong learning.',
        zh: '好奇心是终身学习的内在动力。',
      ),
    ],
    etymology: 'intra-（在内）+ secus（跟随）→ 内在伴随的 → 固有的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'lucrative',
    phonetic: '/ˈluːkrətɪv/',
    meaning: '获利丰厚的，赚钱的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Cloud infrastructure has turned into a highly lucrative business.',
        zh: '云基础设施已成为一项利润丰厚的业务。',
      ),
    ],
    etymology: 'lucrum（利润、财富）+ -ative → 带来丰厚利润的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'empirical',
    phonetic: '/ɪmˈpɪrɪkl/',
    meaning: '实证的，以经验或实验为依据的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Scientific theories must be supported by solid empirical evidence.',
        zh: '科学理论必须有扎实的实证证据加以支撑。',
      ),
    ],
    etymology: '源自希腊语 empeiria（经验、实践）+ -ical → 基于实验观察的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'foster',
    phonetic: '/ˈfɒstə(r)/',
    meaning: '促进，培养，助长',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Open discussion helps foster creativity and critical thinking.',
        zh: '开放的讨论有助于培养创造力与批判性思维。',
      ),
    ],
    etymology: '源自古英语 fostrian（喂养、照料）→ 培育、促进',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'skeptical',
    phonetic: '/ˈskeptɪkl/',
    meaning: '持怀疑态度的，多疑的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Many economists remain skeptical about rapid short-term recovery.',
        zh: '许多经济学家对短期内的快速复苏仍持怀疑态度。',
      ),
    ],
    etymology: 'skeptikos（审视的、探究的）→ 不轻信的、怀疑的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'catalyst',
    phonetic: '/ˈkætəlɪst/',
    meaning: '催化剂，促成变化的因素',
    partOfSpeech: 'n.',
    examples: [
      WordExample(
        en: 'Technological breakthroughs often act as a catalyst for social reform.',
        zh: '技术突破往往充当社会变革的催化剂。',
      ),
    ],
    etymology: 'cata-（向下、完全）+ lyein（松开、分解）→ 加速反应而不自身消耗之物',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'coherent',
    phonetic: '/kəʊˈhɪərənt/',
    meaning: '连贯的，条理清晰的，一致的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'A persuasive essay requires a coherent argument from start to finish.',
        zh: '一篇有说服力的文章需要从头到尾条理连贯的论证。',
      ),
    ],
    etymology: 'co-（共同）+ haerere（粘附）→ 紧密衔接在一起的 → 连贯的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'obsolete',
    phonetic: '/ˈɒbsəliːt/',
    meaning: '淘汰的，过时的，废弃的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Streaming services rapidly rendered optical discs nearly obsolete.',
        zh: '流媒体服务迅速使光盘几乎被淘汰。',
      ),
    ],
    etymology: 'ob-（离开）+ solere（习惯使用）→ 不再被习惯使用的 → 过时的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
  Word(
    spelling: 'tenacious',
    phonetic: '/təˈneɪʃəs/',
    meaning: '坚韧不拔的，顽强的，紧握不放的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Her tenacious effort over three years finally paid off.',
        zh: '她三年来坚韧不拔的努力终于得到了回报。',
      ),
    ],
    etymology: 'tenere（握住、持有）+ -acious → 紧紧抓住不放手的 → 顽强的',
    tags: ['IELTS', 'GRE', '考研'],
  ),
  Word(
    spelling: 'substantiate',
    phonetic: '/səbˈstænʃieɪt/',
    meaning: '用事实证实，证明…有根据',
    partOfSpeech: 'v.',
    examples: [
      WordExample(
        en: 'Applicants must provide documents to substantiate their work experience.',
        zh: '申请人必须提供证明文件以证实其工作经历。',
      ),
    ],
    etymology: 'substance（实质、实体）+ -iate → 赋予实质证据 → 证实',
    tags: ['IELTS', '考研'],
  ),
  Word(
    spelling: 'transient',
    phonetic: '/ˈtrænziənt/',
    meaning: '短暂的，暂住的，瞬态的',
    partOfSpeech: 'adj.',
    examples: [
      WordExample(
        en: 'Most side effects of the vaccine are mild and transient.',
        zh: '该疫苗的大多数副作用都是轻微且短暂的。',
      ),
    ],
    etymology: 'trans-（越过）+ ire（走）+ -ent → 走过去不停留的 → 短暂的',
    tags: ['IELTS', '考研', 'CET6'],
  ),
];
