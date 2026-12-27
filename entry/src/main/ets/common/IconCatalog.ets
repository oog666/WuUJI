export class IconCatalog {
  static readonly spaces: string[] = ['home','living','bedroom','study','kitchen','wardrobe','entry','medicine','camp','office','garage','kids','bath','balcony','garden','pets','gym','school','travel','other'];
  static readonly boxes: string[] = ['medicine','box','tools','clothes','digital','food','papers','books','luggage','camera','music','gifts','wallet','keys','games','sport','power','art','clock'];
  static readonly colors: string[] = ['#D97742', '#3F8E67', '#D98A1C', '#5B7DB1', '#B06AB3', '#7A7067',
    '#B94F68', '#367F87', '#927039', '#8068AA', '#76924D', '#BF6451'];

  static symbol(key: string = 'box'): Resource {
    switch (key) {
      case 'home': return $r('sys.symbol.house');
      case 'living': return $r('sys.symbol.display');
      case 'bedroom': return $r('sys.symbol.bed_double_fill');
      case 'study': return $r('sys.symbol.book');
      case 'kitchen': return $r('sys.symbol.fork_knife');
      case 'wardrobe': return $r('sys.symbol.hat');
      case 'entry': return $r('sys.symbol.key');
      case 'medicine': return $r('sys.symbol.cross_case');
      case 'camp': return $r('sys.symbol.leaf');
      case 'office': return $r('sys.symbol.briefcase');
      case 'garage': return $r('sys.symbol.car');
      case 'kids': return $r('sys.symbol.person_2');
      case 'bath': return $r('sys.symbol.bath');
      case 'balcony': return $r('sys.symbol.sun_max');
      case 'garden': return $r('sys.symbol.flower');
      case 'pets': return $r('sys.symbol.pawprint');
      case 'gym': return $r('sys.symbol.bicycle');
      case 'school': return $r('sys.symbol.graduationcap');
      case 'travel': return $r('sys.symbol.airplane');
      case 'other': return $r('sys.symbol.star');
      case 'box': return $r('sys.symbol.archivebox_fill');
      case 'tools': return $r('sys.symbol.wrench_and_screwdriver');
      case 'clothes': return $r('sys.symbol.hat');
      case 'digital': return $r('sys.symbol.desktop');
      case 'food': return $r('sys.symbol.fork_knife');
      case 'papers': return $r('sys.symbol.doc');
      case 'books': return $r('sys.symbol.book');
      case 'luggage': return $r('sys.symbol.bag');
      case 'camera': return $r('sys.symbol.camera');
      case 'music': return $r('sys.symbol.headphones');
      case 'gifts': return $r('sys.symbol.gift');
      case 'wallet': return $r('sys.symbol.wallet');
      case 'keys': return $r('sys.symbol.key');
      case 'games': return $r('sys.symbol.gamecontroller');
      case 'sport': return $r('sys.symbol.basketball');
      case 'power': return $r('sys.symbol.bolt');
      case 'art': return $r('sys.symbol.paintbrush');
      case 'clock': return $r('sys.symbol.clock');
      default: return $r('sys.symbol.archivebox_fill');
    }
  }

  static label(key: string): string {
    switch (key) {
      case 'home': return '家';
      case 'living': return '客厅';
      case 'bedroom': return '卧室';
      case 'study': return '书房';
      case 'kitchen': return '厨房';
      case 'wardrobe': return '衣柜';
      case 'entry': return '玄关';
      case 'medicine': return '药箱';
      case 'camp': return '露营';
      case 'office': return '办公';
      case 'garage': return '车库';
      case 'kids': return '儿童';
      case 'bath': return '浴室';
      case 'balcony': return '阳台';
      case 'garden': return '花园';
      case 'pets': return '宠物';
      case 'gym': return '运动';
      case 'school': return '学校';
      case 'travel': return '旅行';
      case 'other': return '其他';
      case 'box': return '收纳盒';
      case 'tools': return '工具';
      case 'clothes': return '衣物';
      case 'digital': return '数码';
      case 'food': return '食品';
      case 'papers': return '证件';
      case 'books': return '书籍';
      case 'luggage': return '行李';
      case 'camera': return '摄影';
      case 'music': return '音乐';
      case 'gifts': return '礼物';
      case 'wallet': return '钱包';
      case 'keys': return '钥匙';
      case 'games': return '游戏';
      case 'sport': return '球类';
      case 'power': return '电源';
      case 'art': return '绘画';
      case 'clock': return '钟表';
      default: return '收纳盒';
    }
  }
}
