/**
 * 轻量端侧汉语拼音映射与模糊音匹配纯规则模块（0 @kit.* 依赖）。
 * 覆盖家居、收纳、药品、食品、数码、衣物、容器、颜色、方位、数字及高频同音字。
 */

interface PinyinGroup {
  py: string;
  chars: string;
}

const PINYIN_GROUPS: Array<PinyinGroup> = [
  { py: 'a', chars: '阿啊' },
  { py: 'an', chars: '安按暗案氨' },
  { py: 'ao', chars: '熬奥' },
  { py: 'ba', chars: '把八巴拔疤坝爸吧' },
  { py: 'bai', chars: '白百败摆拜柏' },
  { py: 'ban', chars: '扳板班半办拌瓣' },
  { py: 'bang', chars: '帮绑棒磅' },
  { py: 'bao', chars: '包宝保报抱薄饱剥爆' },
  { py: 'bei', chars: '杯备被北倍背贝' },
  { py: 'ben', chars: '本笨' },
  { py: 'beng', chars: '绷蹦' },
  { py: 'bi', chars: '笔比闭币必避鼻壁臂' },
  { py: 'bian', chars: '边便变扁编辨' },
  { py: 'biao', chars: '表标' },
  { py: 'bie', chars: '别' },
  { py: 'bin', chars: '宾' },
  { py: 'bing', chars: '饼病并冰柄' },
  { py: 'bo', chars: '玻拨波播脖泊博' },
  { py: 'bu', chars: '布不步部补卜' },
  { py: 'ca', chars: '擦' },
  { py: 'cai', chars: '菜才财彩采裁' },
  { py: 'can', chars: '餐参残' },
  { py: 'cang', chars: '仓藏' },
  { py: 'cao', chars: '草槽操' },
  { py: 'ce', chars: '厕测册侧' },
  { py: 'ceng', chars: '层曾' },
  { py: 'cha', chars: '茶插查叉差' },
  { py: 'chai', chars: '拆柴' },
  { py: 'chan', chars: '产' },
  { py: 'chang', chars: '长常场厂尝唱肠' },
  { py: 'chao', chars: '朝超炒潮' },
  { py: 'che', chars: '车撤彻' },
  { py: 'chen', chars: '衬尘晨沉' },
  { py: 'cheng', chars: '橙称成城程撑盛' },
  { py: 'chi', chars: '吃尺匙持池迟齿' },
  { py: 'chong', chars: '充重虫冲宠' },
  { py: 'chou', chars: '抽臭稠' },
  { py: 'chu', chars: '厨储除出初处触楚' },
  { py: 'chuan', chars: '穿传船串' },
  { py: 'chuang', chars: '创床窗' },
  { py: 'chui', chars: '锤吹垂' },
  { py: 'chun', chars: '唇春纯' },
  { py: 'ci', chars: '瓷次此词刺磁' },
  { py: 'cong', chars: '葱从聪' },
  { py: 'cu', chars: '醋粗' },
  { py: 'cui', chars: '脆' },
  { py: 'cun', chars: '存村寸' },
  { py: 'cuo', chars: '搓错' },
  { py: 'da', chars: '大打搭达答' },
  { py: 'dai', chars: '带代袋戴待呆' },
  { py: 'dan', chars: '蛋单淡担但弹' },
  { py: 'dang', chars: '当档挡' },
  { py: 'dao', chars: '刀到倒导道岛' },
  { py: 'de', chars: '的得德' },
  { py: 'deng', chars: '灯等登凳' },
  { py: 'di', chars: '底地第低滴敌弟迪' },
  { py: 'dian', chars: '电店垫点典碘' },
  { py: 'diao', chars: '调掉吊钓' },
  { py: 'die', chars: '碟叠' },
  { py: 'ding', chars: '顶钉定订丁' },
  { py: 'dong', chars: '东冬洞动懂冻' },
  { py: 'dou', chars: '豆都抖兜' },
  { py: 'du', chars: '毒度读独肚杜' },
  { py: 'duan', chars: '短断段端' },
  { py: 'dui', chars: '对堆队' },
  { py: 'dun', chars: '炖顿盾' },
  { py: 'duo', chars: '多朵躲' },
  { py: 'e', chars: '鹅额饿恶' },
  { py: 'er', chars: '二耳儿而尔' },
  { py: 'fa', chars: '发法罚' },
  { py: 'fan', chars: '饭反范翻凡烦' },
  { py: 'fang', chars: '方放防房访芳' },
  { py: 'fei', chars: '肥费飞非废肺' },
  { py: 'fen', chars: '芬分粉份' },
  { py: 'feng', chars: '蜂风封缝峰' },
  { py: 'fu', chars: '服副肤福付符伏附复' },
  { py: 'gai', chars: '钙盖改该' },
  { py: 'gan', chars: '干感肝甘赶敢' },
  { py: 'gang', chars: '钢缸刚岗' },
  { py: 'gao', chars: '膏高搞稿告糕' },
  { py: 'ge', chars: '格个各隔阁歌割搁' },
  { py: 'gei', chars: '给' },
  { py: 'gen', chars: '根跟' },
  { py: 'geng', chars: '更梗' },
  { py: 'gong', chars: '工公供共功' },
  { py: 'gou', chars: '钩够购狗沟' },
  { py: 'gu', chars: '固骨古鼓股谷顾' },
  { py: 'gua', chars: '挂瓜刮' },
  { py: 'guan', chars: '关罐管观馆贯' },
  { py: 'guang', chars: '光广逛' },
  { py: 'gui', chars: '柜归贵规硅龟' },
  { py: 'gun', chars: '滚棍' },
  { py: 'guo', chars: '果过锅国裹' },
  { py: 'hai', chars: '海还孩害' },
  { py: 'han', chars: '含汗寒喊汉' },
  { py: 'hang', chars: '行航' },
  { py: 'hao', chars: '号好耗毫豪' },
  { py: 'he', chars: '盒合和核河何喝荷' },
  { py: 'hei', chars: '黑' },
  { py: 'hen', chars: '很狠痕' },
  { py: 'heng', chars: '横衡' },
  { py: 'hong', chars: '红烘虹宏' },
  { py: 'hou', chars: '后厚喉候' },
  { py: 'hu', chars: '户护壶糊虎互呼胡' },
  { py: 'hua', chars: '花化滑话画划' },
  { py: 'huai', chars: '坏怀' },
  { py: 'huan', chars: '换环欢缓' },
  { py: 'huang', chars: '黄晃慌' },
  { py: 'hui', chars: '灰回会汇绘挥' },
  { py: 'hun', chars: '混婚' },
  { py: 'huo', chars: '货活或火获伙' },
  { py: 'ji', chars: '机剂极寄鸡计挤记集季积急基及吉' },
  { py: 'jia', chars: '架夹家加假甲价' },
  { py: 'jian', chars: '剪检减简见件键建健间肩尖坚兼煎' },
  { py: 'jiang', chars: '酱姜浆将讲降奖' },
  { py: 'jiao', chars: '胶交角脚教叫较校焦' },
  { py: 'jie', chars: '借解节结洁姐戒界接街' },
  { py: 'jin', chars: '巾进金禁近紧筋今津' },
  { py: 'jing', chars: '镜精净静经井景颈' },
  { py: 'jiu', chars: '酒旧久九就救' },
  { py: 'ju', chars: '具橘据局举聚剧锯' },
  { py: 'juan', chars: '卷' },
  { py: 'jue', chars: '觉绝决' },
  { py: 'jun', chars: '菌均军' },
  { py: 'ka', chars: '卡咖' },
  { py: 'kai', chars: '开' },
  { py: 'kan', chars: '看刊' },
  { py: 'kang', chars: '抗康' },
  { py: 'kao', chars: '靠烤考' },
  { py: 'ke', chars: '客可颗克壳咳课科渴' },
  { py: 'keng', chars: '坑' },
  { py: 'kong', chars: '控空恐孔' },
  { py: 'kou', chars: '口扣' },
  { py: 'ku', chars: '裤苦库哭' },
  { py: 'kuai', chars: '块快筷' },
  { py: 'kuan', chars: '宽款' },
  { py: 'kuang', chars: '矿筐框况' },
  { py: 'kui', chars: '葵亏' },
  { py: 'kun', chars: '捆困' },
  { py: 'kuo', chars: '扩括' },
  { py: 'la', chars: '垃拉辣蜡' },
  { py: 'lai', chars: '来赖' },
  { py: 'lan', chars: '蓝兰篮栏懒' },
  { py: 'lang', chars: '浪廊' },
  { py: 'lao', chars: '老烙捞劳' },
  { py: 'le', chars: '乐了' },
  { py: 'lei', chars: '类泪雷' },
  { py: 'leng', chars: '冷' },
  { py: 'li', chars: '里利理立力粒李历例离厘' },
  { py: 'lian', chars: '脸连联莲练帘' },
  { py: 'liang', chars: '两凉亮量粮' },
  { py: 'liao', chars: '料疗聊' },
  { py: 'lie', chars: '列裂' },
  { py: 'lin', chars: '临淋林' },
  { py: 'ling', chars: '灵零领另铃令' },
  { py: 'liu', chars: '六留流硫' },
  { py: 'long', chars: '龙笼' },
  { py: 'lou', chars: '楼露漏' },
  { py: 'lu', chars: '路炉录陆露' },
  { py: 'lv', chars: '绿滤旅率铝' },
  { py: 'luan', chars: '乱卵' },
  { py: 'lun', chars: '轮论' },
  { py: 'luo', chars: '洛落螺罗' },
  { py: 'ma', chars: '麻马码吗妈' },
  { py: 'mai', chars: '买麦卖迈' },
  { py: 'man', chars: '满慢' },
  { py: 'mang', chars: '忙芒' },
  { py: 'mao', chars: '毛帽猫冒贸' },
  { py: 'mei', chars: '美眉没每梅霉' },
  { py: 'men', chars: '门们闷' },
  { py: 'mian', chars: '面棉免' },
  { py: 'miao', chars: '妙苗秒' },
  { py: 'mie', chars: '灭' },
  { py: 'min', chars: '敏民' },
  { py: 'ming', chars: '明名命' },
  { py: 'mo', chars: '抹膜墨磨魔末' },
  { py: 'mu', chars: '沐木目母' },
  { py: 'na', chars: '那拿哪纳' },
  { py: 'nai', chars: '奶耐' },
  { py: 'nan', chars: '男南难' },
  { py: 'nang', chars: '囊' },
  { py: 'nao', chars: '闹脑' },
  { py: 'ne', chars: '呢' },
  { py: 'nei', chars: '内' },
  { py: 'nen', chars: '嫩' },
  { py: 'neng', chars: '能' },
  { py: 'ni', chars: '你泥尼' },
  { py: 'nian', chars: '年粘念' },
  { py: 'niao', chars: '鸟尿' },
  { py: 'nie', chars: '镊捏' },
  { py: 'ning', chars: '柠拧宁凝' },
  { py: 'niu', chars: '牛纽扭' },
  { py: 'nong', chars: '浓农' },
  { py: 'nuan', chars: '暖' },
  { py: 'nuo', chars: '挪糯' },
  { py: 'ou', chars: '偶藕' },
  { py: 'pa', chars: '爬怕' },
  { py: 'pai', chars: '拍排牌' },
  { py: 'pan', chars: '盘判' },
  { py: 'pang', chars: '旁胖' },
  { py: 'pao', chars: '泡跑炮' },
  { py: 'pei', chars: '配赔' },
  { py: 'pen', chars: '喷盆' },
  { py: 'peng', chars: '棚碰膨' },
  { py: 'pi', chars: '皮批啤脾披' },
  { py: 'pian', chars: '片偏篇骗' },
  { py: 'piao', chars: '漂票' },
  { py: 'pin', chars: '品拼' },
  { py: 'ping', chars: '瓶平评屏苹' },
  { py: 'po', chars: '破坡' },
  { py: 'pu', chars: '扑普铺葡' },
  { py: 'qi', chars: '七起气器其奇漆齐' },
  { py: 'qia', chars: '卡恰' },
  { py: 'qian', chars: '钳前签浅千钱欠铅' },
  { py: 'qiang', chars: '墙枪强' },
  { py: 'qiao', chars: '巧桥敲壳' },
  { py: 'qie', chars: '切且茄' },
  { py: 'qin', chars: '亲勤琴' },
  { py: 'qing', chars: '清青轻情晴' },
  { py: 'qiu', chars: '球秋求' },
  { py: 'qu', chars: '取去区曲驱' },
  { py: 'quan', chars: '全泉圈劝' },
  { py: 'que', chars: '缺确' },
  { py: 'qun', chars: '裙群' },
  { py: 'ran', chars: '然燃染' },
  { py: 'rang', chars: '让' },
  { py: 'rao', chars: '绕' },
  { py: 're', chars: '热' },
  { py: 'ren', chars: '人仁认忍' },
  { py: 'reng', chars: '扔仍' },
  { py: 'ri', chars: '日' },
  { py: 'rong', chars: '绒熔容融' },
  { py: 'rou', chars: '柔肉' },
  { py: 'ru', chars: '乳入如' },
  { py: 'ruan', chars: '软' },
  { py: 'run', chars: '润' },
  { py: 'ruo', chars: '弱若' },
  { py: 'sa', chars: '洒撒' },
  { py: 'sai', chars: '腮塞' },
  { py: 'san', chars: '三伞散' },
  { py: 'sang', chars: '嗓' },
  { py: 'sao', chars: '扫' },
  { py: 'se', chars: '色涩' },
  { py: 'sen', chars: '森僧' },
  { py: 'sha', chars: '纱沙' },
  { py: 'shai', chars: '晒筛' },
  { py: 'shan', chars: '衫扇山闪善' },
  { py: 'shang', chars: '上伤商尚' },
  { py: 'shao', chars: '烧少勺' },
  { py: 'she', chars: '社设舌射' },
  { py: 'shen', chars: '身深神伸肾' },
  { py: 'sheng', chars: '生省声剩绳升' },
  { py: 'shi', chars: '室食湿十实试时市式事石视' },
  { py: 'shou', chars: '手收受瘦售' },
  { py: 'shu', chars: '书数输梳蔬术束薯舒熟鼠' },
  { py: 'shua', chars: '刷' },
  { py: 'shuang', chars: '爽霜双' },
  { py: 'shui', chars: '水睡' },
  { py: 'shun', chars: '顺' },
  { py: 'shuo', chars: '说' },
  { py: 'si', chars: '丝四死撕思私' },
  { py: 'song', chars: '松送' },
  { py: 'su', chars: '塑素速苏漱' },
  { py: 'suan', chars: '酸蒜算' },
  { py: 'sui', chars: '随岁碎' },
  { py: 'sun', chars: '损' },
  { py: 'suo', chars: '锁所缩' },
  { py: 'ta', chars: '它他她塔踏' },
  { py: 'tai', chars: '台太胎态' },
  { py: 'tan', chars: '毯探炭弹' },
  { py: 'tang', chars: '糖汤烫堂' },
  { py: 'tao', chars: '套桃陶逃萄' },
  { py: 'te', chars: '特' },
  { py: 'teng', chars: '疼藤' },
  { py: 'ti', chars: '体提替剃梯' },
  { py: 'tian', chars: '天甜添填' },
  { py: 'tiao', chars: '条调跳' },
  { py: 'tie', chars: '贴铁' },
  { py: 'ting', chars: '厅听停挺' },
  { py: 'tong', chars: '痛桶通铜同统' },
  { py: 'tou', chars: '头透投' },
  { py: 'tu', chars: '涂图土吐' },
  { py: 'tuan', chars: '团' },
  { py: 'tui', chars: '退推腿' },
  { py: 'tun', chars: '囤吞' },
  { py: 'tuo', chars: '拖脱托' },
  { py: 'wa', chars: '袜挖瓦' },
  { py: 'wai', chars: '外' },
  { py: 'wan', chars: '完万碗弯晚玩' },
  { py: 'wang', chars: '网王忘往望' },
  { py: 'wei', chars: '卫维围胃微位未味尾' },
  { py: 'wen', chars: '温文稳问闻' },
  { py: 'wo', chars: '卧我握' },
  { py: 'wu', chars: '物五雾无屋乌污午' },
  { py: 'xi', chars: '洗吸细喜西戏席稀息' },
  { py: 'xia', chars: '下夏虾' },
  { py: 'xian', chars: '线先现鲜咸闲显' },
  { py: 'xiang', chars: '箱想香项向像响象' },
  { py: 'xiao', chars: '小消削效笑销' },
  { py: 'xie', chars: '鞋写卸谢协斜' },
  { py: 'xin', chars: '新心信锌' },
  { py: 'xing', chars: '杏星行性形醒' },
  { py: 'xiong', chars: '胸熊' },
  { py: 'xiu', chars: '修袖绣休' },
  { py: 'xu', chars: '需续虚序' },
  { py: 'xuan', chars: '玄选宣旋' },
  { py: 'xue', chars: '靴血雪学' },
  { py: 'xun', chars: '训寻熏' },
  { py: 'ya', chars: '牙压鸭亚呀' },
  { py: 'yan', chars: '眼盐炎颜烟研验' },
  { py: 'yang', chars: '阳养样洋羊氧' },
  { py: 'yao', chars: '药要咬钥腰摇' },
  { py: 'ye', chars: '叶液业夜野也' },
  { py: 'yi', chars: '衣医椅一已以益意移姨易艺' },
  { py: 'yin', chars: '银饮印引阴音' },
  { py: 'ying', chars: '硬影应英营迎' },
  { py: 'yong', chars: '用涌永' },
  { py: 'you', chars: '油优有又由右' },
  { py: 'yu', chars: '羽浴雨鱼预余玉育愈' },
  { py: 'yuan', chars: '原圆远院元员园' },
  { py: 'yue', chars: '月越约阅' },
  { py: 'yun', chars: '晕运云匀' },
  { py: 'za', chars: '杂砸' },
  { py: 'zai', chars: '在再载' },
  { py: 'zan', chars: '暂' },
  { py: 'zang', chars: '脏' },
  { py: 'zao', chars: '皂早造澡' },
  { py: 'ze', chars: '则责' },
  { py: 'zeng', chars: '增赠' },
  { py: 'zha', chars: '榨炸扎' },
  { py: 'zhai', chars: '摘窄' },
  { py: 'zhan', chars: '粘占展站' },
  { py: 'zhang', chars: '张长账涨掌' },
  { py: 'zhao', chars: '找照罩招' },
  { py: 'zhe', chars: '这遮折者' },
  { py: 'zhen', chars: '针真震枕诊' },
  { py: 'zheng', chars: '整证正蒸睁' },
  { py: 'zhi', chars: '纸支只脂止指植至质制汁直' },
  { py: 'zhong', chars: '中重种钟终' },
  { py: 'zhou', chars: '周粥轴' },
  { py: 'zhu', chars: '主煮柱注住助珠' },
  { py: 'zhua', chars: '抓' },
  { py: 'zhuang', chars: '装妆状' },
  { py: 'zhui', chars: '追' },
  { py: 'zhun', chars: '准' },
  { py: 'zhuo', chars: '桌' },
  { py: 'zi', chars: '子紫自字滋' },
  { py: 'zong', chars: '棕总纵' },
  { py: 'zu', chars: '组足租阻' },
  { py: 'zuan', chars: '钻' },
  { py: 'zui', chars: '最嘴' },
  { py: 'zun', chars: '尊' },
  { py: 'zuo', chars: '左做坐昨' }
];

function buildCharPinyinMap(): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < PINYIN_GROUPS.length; i++) {
    const group: PinyinGroup = PINYIN_GROUPS[i];
    for (let j = 0; j < group.chars.length; j++) {
      const ch: string = group.chars.charAt(j);
      if (!map.has(ch)) {
        map.set(ch, group.py);
      }
    }
  }
  return map;
}

const CHAR_PINYIN_MAP: Map<string, string> = buildCharPinyinMap();

/** 普通话常见模糊音归一化：zh->z, ch->c, sh->s, l->n, ing->in, eng->en, ang->an */
function normalizeFuzzySyllable(raw: string): string {
  let s: string = raw.toLowerCase();
  if (s.startsWith('zh')) {
    s = 'z' + s.substring(2);
  } else if (s.startsWith('ch')) {
    s = 'c' + s.substring(2);
  } else if (s.startsWith('sh')) {
    s = 's' + s.substring(2);
  }
  if (s.startsWith('l')) {
    s = 'n' + s.substring(1);
  }
  if (s.endsWith('ing')) {
    s = s.substring(0, s.length - 3) + 'in';
  } else if (s.endsWith('eng')) {
    s = s.substring(0, s.length - 3) + 'en';
  } else if (s.endsWith('ang')) {
    s = s.substring(0, s.length - 3) + 'an';
  }
  return s;
}

function toHalfWidthAscii(text: string): string {
  let out: string = '';
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code >= 0xff01 && code <= 0xff5e) {
      out += String.fromCharCode(code - 0xfee0);
    } else if (code === 0x3000) {
      out += ' ';
    } else {
      out += text.charAt(i);
    }
  }
  return out;
}

/** 清洗语音转写或候选名称：全角转半角、转小写、去除空白与常见标点符号。 */
export function normalizeVoiceText(text: string): string {
  if (!text) {
    return '';
  }
  const lowered: string = toHalfWidthAscii(text).toLowerCase();
  return lowered.replace(/[\s，。！？、；：“”‘’"'`~·\-—_（）()【】\[\]{}<>《》/\\.,!?;:+]+/g, '');
}

/** 转换为归一化无声调拼音串（未知汉字保留原字符，字母数字保留小写）。 */
export function toNormalizedPinyin(text: string): string {
  const cleaned: string = normalizeVoiceText(text);
  if (cleaned.length === 0) {
    return '';
  }
  let out: string = '';
  for (let i = 0; i < cleaned.length; i++) {
    const ch: string = cleaned.charAt(i);
    const py: string | undefined = CHAR_PINYIN_MAP.get(ch);
    if (py !== undefined) {
      out += normalizeFuzzySyllable(py);
    } else {
      out += ch;
    }
  }
  return out;
}

/** 计算两个字符串的 Levenshtein 编辑距离。 */
export function levenshteinDistance(a: string, b: string): number {
  const m: number = a.length;
  const n: number = b.length;
  if (m === 0) {
    return n;
  }
  if (n === 0) {
    return m;
  }
  const prev: Array<number> = [];
  const curr: Array<number> = [];
  for (let j = 0; j <= n; j++) {
    prev.push(j);
    curr.push(0);
  }
  for (let i = 1; i <= m; i++) {
    curr[0] = i;
    const ca: string = a.charAt(i - 1);
    for (let j = 1; j <= n; j++) {
      const cost: number = ca === b.charAt(j - 1) ? 0 : 1;
      const delCost: number = prev[j] + 1;
      const insCost: number = curr[j - 1] + 1;
      const subCost: number = prev[j - 1] + cost;
      curr[j] = Math.min(delCost, Math.min(insCost, subCost));
    }
    for (let j = 0; j <= n; j++) {
      prev[j] = curr[j];
    }
  }
  return prev[n];
}

/**
 * 名称匹配分级打分：
 * - 100：归一化后精确匹配
 * - 80：子串或前缀命中
 * - 70：拼音同音/模糊音归一化命中
 * - 55：编辑距离近似命中
 * - 0：无关
 */
export function scoreNameMatch(query: string, candidate: string): number {
  const nq: string = normalizeVoiceText(query);
  const nc: string = normalizeVoiceText(candidate);
  if (nq.length === 0 || nc.length === 0) {
    return 0;
  }
  if (nq === nc) {
    return 100;
  }
  if (nc.includes(nq) || (nc.length >= 2 && nq.includes(nc))) {
    return 80;
  }
  const pq: string = toNormalizedPinyin(nq);
  const pc: string = toNormalizedPinyin(nc);
  if (pq.length >= 2 && pc.length >= 2) {
    if (pq === pc || pc.includes(pq) || (nc.length >= 2 && pq.includes(pc))) {
      return 70;
    }
  }
  const maxTextLen: number = Math.max(nq.length, nc.length);
  const minTextLen: number = Math.min(nq.length, nc.length);
  if (maxTextLen >= 2 && minTextLen >= 2) {
    const textDist: number = levenshteinDistance(nq, nc);
    const maxAllowed: number = maxTextLen >= 6 ? 2 : 1;
    if (textDist <= maxAllowed && textDist / maxTextLen <= 0.5) {
      return 55;
    }
  }
  const maxPyLen: number = Math.max(pq.length, pc.length);
  if (maxPyLen >= 4 && Math.min(pq.length, pc.length) >= 3) {
    const pyDist: number = levenshteinDistance(pq, pc);
    const pyAllowed: number = maxPyLen >= 8 ? 2 : 1;
    if (pyDist <= pyAllowed) {
      return 55;
    }
  }
  return 0;
}
