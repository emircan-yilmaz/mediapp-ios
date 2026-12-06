# Ortak test dosyaları

Zamanlama motoru üç yerde yazılıyor: backend (C#), Android (Kotlin) ve iOS (Swift). Buradaki dosyalar üçünün aynı sonucu hesapladığını doğrular: `schedules/` doz saatlerini, `as-needed/` gerektiğinde alınan ilaçların durumunu.

Bu klasörün asıl yeri backend deposu. Android ve iOS depoları birer kopyasını taşır. Bir dosya eklenir ya da değişirse kopyalar da güncellenmeli; yoksa motorlar farklı sözleşmeyi test eder.

## Biçim

`schedules/*.json`:

```json
{
  "description": "Her gün 08:00 ve 20:00",
  "timeZone": "Europe/Istanbul",
  "schedule": {
    "startDate": "2026-12-01",
    "endDate": null,
    "rule": { "kind": "daily", "times": ["20:00", "08:00"] }
  },
  "from": "2026-12-01",
  "to": "2026-12-03",
  "expected": ["2026-12-01T08:00:00+03:00", "..."]
}
```

- `rule`, API'deki ve veritabanındaki biçimin aynısıdır.
- `from`, `to`, `startDate` ve `endDate` saat dilimindeki takvim günleridir; hepsi dahildir.
- `expected` zaman sırasındadır. Her eleman yerel saati ve o andaki farkı (offset) birlikte taşır.
- `taken` isteğe bağlıdır: planlı dozların gerçekte ne zaman alındığını verir (`[{ "scheduledFor": "...", "takenAt": "..." }]`). Doz kaydırmayı test eden dosyalarda bulunur.

## Kurallar (sözleşme)

- `daily`, `weekly` ve `everyNDays` saatleri her gün sıralanır. `weekly` günleri ISO numarasıyla yazılır: 1 pazartesi, 7 pazar. `everyNDays` sayımı zamanlamanın başlangıç gününden yapılır, sorgunun başından değil.
- `interval` gerçek geçen süreyle sayılır: yaz saati geçişinde duvar saati bir saat kayar.
- Yaz saatine geçişte olmayan bir saat, boşluğun uzunluğu kadar ileri kayar (02:30 → 03:30). İki saat bu yüzden aynı ana düşerse doz bir kez sayılır.
- Kış saatine dönüşte iki kez yaşanan bir saatin ilki alınır.
- `asNeeded` planlı doz üretmez.
- `interval` kuralında `shiftOnLateDose` açıksa, alınan her doz sonrakini kendi alındığı andan sayar. Bir aralıktan fazla erken alınan doz planı geriye götüremeyeceği için yok sayılır. Saati sabit kurallar (`daily`, `weekly`, `everyNDays`) ve `shiftOnLateDose` kapalı aralıklar alınma saatlerine bakmaz.
- `interval` kuralında `maxDosesPerDay` varsa plan her gün `firstDoseAt` saatinde yeniden başlar; bir günde en fazla o kadar doz, aralarında `everyHours` gerçek saat olacak şekilde planlanır. Son doz ertesi günün ilk dozundan önce biter; gece yarısını geçen doz ertesi güne düşer ve yalnızca o gün sorulsa da çıkar. Günlük sayı planı sabitlediği için `shiftOnLateDose` kapalı olmalıdır. Aralık 24 saatten uzun olamaz ve sayı `24 / everyHours` sınırını aşamaz. Böylece "8 saatte bir, günde 2 doz" gece dozunu dışarıda bırakır.

## Gerektiğinde alınan ilaçlar

`as-needed/*.json`, gerektiğinde alınan bir ilacın belli bir andaki durumunu test eder:

```json
{
  "description": "08:00 ve 13:20'de alınan Parol, 16:00'da: en erken 19:20",
  "rule": { "kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 4 },
  "takenAt": ["2026-12-01T08:00:00+03:00", "2026-12-01T13:20:00+03:00"],
  "now": "2026-12-01T16:00:00+03:00",
  "expected": {
    "lastTakenAt": "2026-12-01T13:20:00+03:00",
    "nextAllowedAt": "2026-12-01T19:20:00+03:00",
    "takenInLast24Hours": 2,
    "canTakeNow": false
  }
}
```

- `minHoursBetween` ve `maxPerDay` isteğe bağlıdır. Girilmeyen sınır kuralda hiç yazılmaz ve uygulanmaz; `{ "kind": "asNeeded" }` sınırsız bir kuraldır.
- `lastTakenAt`: `now`'dan önceki ya da tam `now`'daki son doz.
- `takenInLast24Hours`: (`now` − 24 saat, `now`] aralığındaki doz sayısı. Tam 24 saat önceki doz artık sayılmaz.
- `nextAllowedAt`: `now`'dan itibaren girilen şartları sağlayan ilk an. Birinci şart, son dozdan en az `minHoursBetween` saat sonra olmak. İkincisi, kendisiyle birlikte geriye doğru 24 saatte en fazla `maxPerDay` doz bulunmak. O an `now`'ın kendisiyse değer `null`'dır. Hiç sınır yoksa her zaman `null`'dır.
- `canTakeNow`: Sınır girilmişse, `nextAllowedAt` `null` iken `true`, değilse `false`. Hiç sınır girilmemişse `null`: elde ölçülecek bir şey yok, uygulama "alabilirsin" dememeli.

## Beklenen değerleri üretmek

Beklenen değerler test edilen motorlarla üretilmez. `oracle/schedules.py` ve `oracle/as_needed.py` Python'un `zoneinfo` kütüphanesini kullanır. `as_needed.py` motorların kapalı formülü yerine tanımı dakika dakika dener; böylece iki taraf aynı sonuca farklı yollardan varır.

Yeni bir durum eklemek için betikteki `CASES` listesine bir satır ekleyip betiği çalıştır (repo kökünden):

```sh
python3 -I fixtures/oracle/schedules.py fixtures/schedules
python3 -I fixtures/oracle/as_needed.py fixtures/as-needed
```

Var olan dosyalar byte byte aynı çıkar. İçeriği değişen bir dosya, sözleşmenin değiştiği anlamına gelir; bu bilinçli bir değişiklik değilse durup bakmak gerekir. Beklenen değerleri hiçbir zaman motorun çıktısından kopyalama.
