class GiftQuotes {
  const GiftQuotes._();

  static const List<({String text, String source})> items = [
    (
      text: 'Şüphesiz güçlükle beraber bir kolaylık vardır.',
      source: 'İnşirah Suresi, 5–6',
    ),
    (
      text: 'Allah’a en sevimli amel, az da olsa devamlı olanıdır.',
      source: 'Hadis-i Şerif (Buhârî)',
    ),
    (
      text: 'Ey iman edenler! Sabır ve namazla Allah’tan yardım isteyin.',
      source: 'Bakara Suresi, 153',
    ),
    (
      text: 'Büyük yolculuklar tek bir güzel niyet ve küçük bir adımla başlar.',
      source: 'Günün Notu',
    ),
    (
      text: 'Rabbin seni ne terk etti ne de sana darıldı.',
      source: 'Duhâ Suresi, 3',
    ),
    (
      text: 'Bugün kıldığın her bir vakit, gönlüne bırakılmış kalıcı bir huzurdur.',
      source: 'Günün Notu',
    ),
    (
      text: 'Rabbim! Göğsümü genişlet, işimi bana kolaylaştır.',
      source: 'Tâhâ Suresi, 25–26',
    ),
    (
      text: 'Kendine karşı şefkatli ol; önemli olan kusursuzluk değil, niyet ve devamlılıktır.',
      source: 'Günün Notu',
    ),
    (
      text: 'Şüphesiz Allah sabredenlerle beraberdir.',
      source: 'Bakara Suresi, 153',
    ),
    (
      text: 'Kalpler ancak Allah’ı anmakla huzur bulur.',
      source: 'Ra’d Suresi, 28',
    ),
    (
      text: 'Dünkü eksiklik bugün için yük değil; bugünkü her secde yeni bir başlangıçtır.',
      source: 'Günün Notu',
    ),
    (
      text: 'Allah kimseye gücünün üstünde bir yük yüklemez.',
      source: 'Bakara Suresi, 286',
    ),
    (
      text: 'Bir kutucuk daha dolduğunda, sabrın nasıl güzel bir çiçeğe dönüştüğünü hatırla.',
      source: 'Günün Notu',
    ),
    (
      text: 'Sabırla atılan her adımın sonunda ferahlık ve sekînet vardır.',
      source: 'Günün Notu',
    ),
    (
      text: 'Yalnız sana ibadet eder ve yalnız senden yardım dileriz.',
      source: 'Fâtiha Suresi, 5',
    ),
    (
      text: 'Dua, kalbin sessiz ama en güçlü yol arkadaşıdır.',
      source: 'Günün Notu',
    ),
  ];

  static ({String text, String source}) forDay(DateTime date, {int offset = 0}) {
    final dayOfYear = date.difference(DateTime(date.year, 1, 1)).inDays;
    final idx = (dayOfYear + offset).abs() % items.length;
    return items[idx];
  }
}
