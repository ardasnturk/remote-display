<p align="center"><img src="docs/icon.png" width="128" height="128" alt="Remote Display simgesi"></p>

<h1 align="center">Remote Display</h1>

<p align="center">Mac'inizin pencereleri iPhone ve iPad'inizde: her seferinde bir pencere, elinizdeki ekrana göre boyutlanmış.</p>

<p align="center"><a href="https://remote-display.ardasnturk.com">Web sitesi</a> · <a href="README.md">English</a></p>

Ekran paylaşımı tüm masaüstünü gönderir; iPhone ya da iPad'de küçücük bir Mac'e
bakarsınız. Remote Display tek bir pencere gönderir. O pencereyi Mac'te cihazınıza
göre yeniden boyutlar; yazılar okunur kalır, siyah boşluk olmaz. Pencereler
arasında uygulamalar arasında geçer gibi geçersiniz.

Remote Display ücretsiz ve açık kaynaktır. Hesap da sunucu da yoktur: cihazlarınız
Mac'inize doğrudan, uçtan uca şifreli olarak, yerel ağda ya da Tailscale üzerinden
bağlanır.

## Özellikler

**Tüm pencereleri görün**
* Eşleştirilmiş tüm Mac'ler tek rafta; seçiminize göre yerel ağdan ya da Tailscale üzerinden bağlanın
* Hangi Mac'lere ulaşılabildiğini, pillerini ve boş disk alanlarını bir bakışta görün; birini kilitleyin, uyutun ya da Face ID veya Touch ID ile kilidini açın
* Prize takılı bir Mac'i uyanık tutun, ona her zaman ulaşın
* Mac'teki açık pencerelerin canlı küçük resimleriyle genel görünüm ve arama
* Mac'in ekranları ve uygulamaları: birine dokunun, Mac'te açılsın

**Mac'i kullanır gibi kullanın**
* Dokunma: tıklamak için dokunun, sağ tık için iki parmakla dokunun, ivmeli kaydırın, sürüklemek için basılı tutup hareket ettirin
* Küçük düğmeler için görüntünün altında bir trackpad; tam ekranda tüm görüntü trackpad olur
* iPad'de trackpad ve fare, imleçle birlikte
* Tüm kısayollarıyla donanım klavyesi ya da ekran klavyesi
* Geri Al, Kes, Kopyala, Yapıştır, Tümünü Seç, Esc, Tab, ok tuşları ve basılı kalan ⌘ ⌥ ⌃ ⇧ içeren düzenleme çubuğu
* Pano iki yönde çalışır

**Uygulama değiştirir gibi geçin**
* Hızlı Aç: bir pencerenin ya da uygulamanın birkaç harfini yazın
* ⌘1–⌘9 bir pencereye atlar, ⌃Tab ve ⌃⇧Tab sonrakine ve öncekine geçer
* iPad'de her Mac penceresi, iPad uygulamalarınızın yanında kendi iPad penceresi olabilir

**Net bir görüntü**
* Saniyede 60 kareye kadar donanım H.264, bit hızı ağınıza göre ayarlanır
* Pencere değişmeyi bıraktığında bir kez daha tam kalitede gönderilir
* Otomatik, Yüksek, Dengeli ve Veri Tasarrufu

## Kurulum

**Mac.** DMG'yi [son sürümden](https://github.com/ardasnturk/remote-display/releases/latest) indirin ya da Homebrew kullanın:

```sh
brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
brew install --cask remote-display
```

Mac için Remote Display macOS 15 veya üstünü gerektirir ve menü çubuğunda çalışır.

**iPhone ve iPad.** [TestFlight betasına](https://testflight.apple.com/join/F4h9AK37) katılın. iOS ya da iPadOS 18 veya üstünü gerektirir.

## İlk ayar

1. Mac'te Remote Display'i açın ve istediği iki izni verin:
   * **Ekran Kaydı:** pencerelerinizi gösterebilmesi için
   * **Erişilebilirlik:** dokunuşlarınızın ve tuşlarınızın Mac'e ulaşması için
2. Menüsünden **iPhone veya iPad Eşleştir…** seçeneğini seçin. Bir QR kod çıkar.
3. iPhone ya da iPad'de Remote Display'i açın ve kodu okutun.

Kod beş dakika geçerlidir ve bir kez kullanılır. Eşleştikten sonra cihaz Mac'i kendisi bulur.

## Remote Code

[Remote Code](https://github.com/ardasnturk/remote-code), Mac'inizdeki kodlama
ajanlarını telefonunuzdan yönetmenizi sağlar. Remote Display'i onun Eklentiler
ekranından ekleyin; orada bir Ekran sekmesi olur. Remote Code eşleştirmeyi kendi
şifreli bağlantısı üzerinden yapar, QR kod okutmanız gerekmez. Gerektiğinde Mac
uygulamasını Remote Code açar, çünkü macOS Ekran Kaydı ve Erişilebilirlik iznini
uygulamaya verir.

## Gizlilik ve güvenlik

* Cihazlar tek kullanımlık bir kodla bir kez eşleşir. Sonrasında Mac yalnızca eşleştiği anahtarları kabul eder.
* Her bağlantı Noise protokolünü (`Noise_IK_25519_ChaChaPoly_SHA256`) kullanır; Mac'in anahtarı QR koddan gelir, aradaki kimse Mac'iniz gibi davranamaz.
* Anahtarlar her cihazda Anahtar Zinciri'nde kalır.
* Analitik, hesap ve sunucu yok. Mac uygulaması güncellemeler için GitHub'a bakar; kendiliğinden yaptığı tek istek budur.

Ayrıntılar [docs/PROTOCOL.md](docs/PROTOCOL.md) içinde. Güvenlik açıklarını
[SECURITY.md](SECURITY.md) dosyasında anlatıldığı gibi bildirin.

## Kaynaktan derleme

```sh
brew install xcodegen
xcodegen generate
open RemoteDisplay.xcodeproj
```

Testler: `swift test`. Mac uygulaması açıkken `scripts/live-test.sh` onunla
eşleşir ve iki saniye boyunca bir pencere yayınlar.

## Lisans

[MIT](LICENSE).
