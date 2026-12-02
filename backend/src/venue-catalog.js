// Venue-owned/government addresses, checked 2026-11-30. No coordinates or API keys.
// Aliases are exact venue names, not fuzzy matches against nearby places.
export const venueCatalog = [
  {id: 'expo-dome', query: '花博爭艷館', address: '臺北市中山區玉門街1號',
    aliases: ['花博公園 爭艷館', '花博爭艷館'],
    sourceUrl: 'https://www.expopark.taipei/FieldInfo_Detail.aspx?n=205&s=45'},
  {id: 'ntu-sports', query: '國立臺灣大學綜合體育館', address: '臺北市大安區羅斯福路四段1號',
    aliases: ['國立臺灣大學綜合體育館', '國立臺灣大學綜合體育館1F&3F&4F', '國立臺灣大學綜合體育館 3 樓主球場'],
    sourceUrl: 'https://iplay.sports.gov.tw/GymInfo/Index/2811?PP=Traffic'},
  {id: 'hakka-taipei', address: '臺北市中正區汀州路三段2號', aliases: ['台北市客家文化中心'],
    sourceUrl: 'https://ssl.thcp.org.tw/tours/culture-center'},
  {id: 'formosa-boulevard', address: '高雄市新興區中山一路115號', aliases: ['O5/R10高雄捷運美麗島站', '高雄捷運美麗島站'],
    sourceUrl: 'https://www.krtc.com.tw/Guide/station_map?id=6d709285233f48249ff3668e5851e6a0'},
  {id: 'ntus-sports', address: '臺中市北區雙十路一段16號', aliases: ['台中-臺體大體育館', '國立臺灣體育運動大學體育館'],
    sourceUrl: 'https://admission.ntus.edu.tw/index.php?article_id=41363&code=list&flag=detail&ids=1164'},
  {id: 'taipei-city-mall', address: '臺北市中正區市民大道一段100號',
    aliases: ['台北地下街', '台北地下街 1 號廣場', '台北地下街Y區1號廣場(Y27出口旁', '台北地下街 第一廣場(靠近出口Y27&Y28)', '台北地下街 Y27 廣場'],
    sourceUrl: 'https://www.tcma.gov.taipei/News_Content.aspx?n=0D4E37187A7154F0&s=3CDB32A9AC16BEEA&sms=42464882E656FEC0'},
  {id: 'kaohsiung-station', address: '高雄市三民區建國二路320號',
    aliases: ['高雄車站-B1｜高雄駅一番街 北站・南站-B2｜台鐵連通道-B3', '高雄車站 B1｜北廣場+中央大廳舞台 B2｜高雄駅一番街 北站+南站',
      '高雄車站 B1｜北廣場・中央廣場舞台 B2｜高雄駅一番街 北站+南站', '高雄駅 一番街北站 B2',
      '高雄駅 一番街 北站B2 (高雄捷運 高雄車站 北站B2，往3、4號出口)'],
    sourceUrl: 'https://www.krtc.com.tw/Guide/station_info?id=6da2a00af2ee48d9ac714e85cc23058b'},
  {id: 'taichung-cultural-park', address: '臺中市南區復興路三段362號',
    aliases: ['文化部文化資產園區 願景館一樓', '台中文化資產園區-B03藝文展覽館 B館', '台中文化創意產業園區-雅堂館'],
    sourceUrl: 'https://travel.taichung.gov.tw/zh-tw/attractions/intro/798'},
  {id: 'wtc-taichung', address: '臺中市西屯區天保街60號', aliases: ['臺中世界貿易中心二館'],
    sourceUrl: 'https://www.wtctxg.org.tw/wtctxg/equipment/intro'},
  {id: 'words-live-station', address: '臺中市東區自由二街91號', aliases: ['沃茲新創空間 Words Live | 站前館(多功能二館)'],
    sourceUrl: 'https://space.wordslive.com.tw/'},
  {id: 'fancy-space', query: '理想間 Fancy space', address: '臺北市中山區明水路659號', aliases: ['理想間', '理想間 Fancy space', '理想間 Fancy space 1F & B1F'],
    sourceUrl: 'https://www.pickoneplace.com/index.php/area/11012'},
  {id: 'tien-center', query: '耕莘文教院', address: '臺北市中正區辛亥路一段22號', aliases: ['耕莘文教院', '耕莘文教院 多功能禮堂'],
    sourceUrl: 'https://www.tec.org.tw/?cat=31'},
  {id: 'tainex-1', address: '臺北市南港區經貿二路1號', aliases: ['南港展覽館 一館', '南港展覽館1館'],
    sourceUrl: 'https://www.tainex.com.tw/about/operator'},
  {id: 'tainex-2', address: '臺北市南港區經貿二路2號', aliases: ['南港展覽館二館 1樓', '南港展覽館2館'],
    sourceUrl: 'https://www.tainex.com.tw/about/operator'},
  {id: 'skm-zuoying', address: '高雄市左營區高鐵路123號',
    aliases: ['新光三越高雄左營店', '新光三越高雄左營店10F國際活動展演中心', '新光三越高雄左營店10F (活動會館)', '高雄高鐵左營新光三越 10樓'],
    sourceUrl: 'https://www.skm.com.tw/branch/12/1351'},
  {id: 'meetmegd', address: '高雄市橋頭區橋南路雅歌巷1號', aliases: ['覓蜜基地 Meetmegd ｜大型展演空間'],
    sourceUrl: 'https://www.meetmegd.com/'},
  {id: 'longshan', query: '龍山文創基地', address: '臺北市萬華區西園路一段145號',
    aliases: ['龍山文創基地', '龍山文創基地(捷運龍山寺B2)', '龍山文創基地 B廣場+C廣場/特製庫Cut Garage'],
    sourceUrl: 'https://longshan-b2.taipei/home/zh-tw/rule'},
  {id: 'songshan', address: '臺北市信義區光復南路133號', aliases: ['松山文創園區', '松山文創園區-五號倉庫', '松山文創園區 3、4、5 號倉庫'],
    sourceUrl: 'https://travel.taipei/zh-tw/attraction/details/229'},
  {id: 'nkust-nanzih', address: '高雄市楠梓區海專路142號', aliases: ['高科大楠梓校區行政大樓前廣場'],
    sourceUrl: 'https://mee.nkust.edu.tw/p/412-1064-10185.php?Lang=zh-tw'},
  {id: 'breeze-center', address: '臺北市松山區復興南路一段39號', aliases: ['台北微風廣場 1樓戶外區', '台北微風廣場藝文中心'],
    sourceUrl: 'https://www.breeze.com.tw/en/branches/001'},
  {id: 'icc-tainan', query: '大台南會展中心', address: '臺南市歸仁區歸仁十二路3號', aliases: ['大台南會展中心', '大臺南會展中心 會議棟1F 特展區'],
    sourceUrl: 'https://icctainan.com/'},
  {id: 'tainan-cultural-park', address: '臺南市東區北門路二段16號', aliases: ['臺南文化創意產業園區-1A香蕉商場'],
    sourceUrl: 'https://www.b16tainan.com.tw/cmsdetail.aspx?cmid=11'},
  {id: 'postal-museum', address: '臺北市中正區重慶南路二段45號', aliases: ['台北：郵政博物館10F大禮堂'],
    sourceUrl: 'https://museum.post.gov.tw/post/Postal_Museum/museum/index.jsp?ID=144'},
  {id: 'kec', address: '高雄市前鎮區成功二路39號', aliases: ['高雄展覽館北館1F', '高雄展覽館北館'],
    sourceUrl: 'https://www.kecc.com.tw/zh-tw/traffic'},
  {id: 'fcu-sports', address: '臺中市西屯區文華路100號', aliases: ['逢甲大學 育樂館', '台中逢甲大學育樂館'],
    sourceUrl: 'https://www.sportscenter.fcu.edu.tw/'},
  {id: 'ncku-hall', address: '臺南市東區大學路2號', aliases: ['成大商圈會館'],
    sourceUrl: 'https://tainanshopping.tw/news/4', addressSourceUrl: 'https://deh.csie.ncku.edu.tw/extn/poi_detail/32199'},

  {id: 'renli-temple', address: '花蓮縣吉安鄉中正路二段66號', aliases: ['花蓮縣吉安鄉萬善廟'],
    sourceUrl: 'https://ws.moi.gov.tw/001/Upload/OldFile/civil_download_file/21.%E8%8A%B1%E8%93%AE%E7%B8%A3.pdf',
    aliasSourceUrl: 'https://www.doujin.com.tw/events/info/2535'},

];

export function normalizeVenueText(value) {
  const replacements = {台: '臺', 区: '區', 园: '園', 号: '號', 东: '東'};
  return String(value ?? '').normalize('NFKC').replace(/[台区园号东]/g, c => replacements[c])
    .replace(/^\[(?:北|中|南|東)部\]\s*/, '').replace(/\s+/g, '').toLowerCase();
}
const aliases = new Map(venueCatalog.flatMap(venue => [...venue.aliases, venue.query ?? venue.address]
  .map(alias => [normalizeVenueText(alias), venue])));
export function knownVenue(name) { return aliases.get(normalizeVenueText(name)) ?? null; }
