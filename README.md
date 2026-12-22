<p align="center"><img src="docs/logo.png" width="128" alt="Ajan Paneli logosu"></p>
<h1 align="center">Ajan Paneli</h1>
<p align="center">Claude Code oturumlarını masaüstünde canlı izleyen küçük bir macOS paneli.<br>
Hangisi çalışıyor, hangisi bitti, hangisi senden izin bekliyor: tek bakışta.</p>
<p align="center"><img src="docs/tanitim.gif" width="470" alt="Panelin hareketli görüntüsü"></p>

*[English below](#english)*

## Neden?

Aynı anda birkaç ajan çalıştırınca pencereler arasında "bu bitti mi, şu benden izin mi istiyor?" diye dolaşmak yoruyor.
Bazıları bunun için Stream Deck alıyor. Ajan Paneli aynı işi ek donanım olmadan, ekranın köşesinde yapıyor.

## Özellikler

- **Canlı durum:** Çalışan ajan bilgisayarında yazar, izin bekleyen zıplar, biten gülümser, hata alan devrilir, boşta kalan uyur.
- **Küçük görünüm:** Paneli küçültünce masaüstünde yalnızca karakterler kalır.
- **Renk projeyi, karakter ajanı gösterir:** 8 renk ve 6 karakter arasından seç, kutuları sürükleyip sırala.
- **Tıkla, git:** Terminal'de yalnızca o ajanın penceresi ve sekmesi öne gelir.
- **Sesli haber:** İzin gerektiğinde ve sen başka uygulamadayken iş bittiğinde.
- **Hafif:** Animasyonları grafik katmanı oynatır; 6 ajanla işlemci kullanımı ölçümde %1'in altında kaldı.

<p align="center"><img src="docs/mini.png" width="350" alt="Küçük görünüm"></p>
<p align="center"><img src="docs/ozellestir.png" width="390" alt="Özelleştirme ekranı"></p>

## Kurulum

Gerekenler: macOS 14 veya üstü, [Claude Code](https://code.claude.com/docs) ve Xcode Komut Satırı Araçları (`xcode-select --install`).

```bash
git clone https://github.com/Vanccha/ajan-paneli.git
cd ajan-paneli
./kur.sh
```

`kur.sh` uygulamayı derleyip Uygulamalar'a koyar, `~/.claude/settings.json` dosyanı yedekler ve gerekli hook'ları ekler. Diğer ayarlarına dokunmaz.
Mac'le birlikte başlatmak için menü çubuğundaki karaktere sağ tıkla. Bir terminal ajanına ilk tıkladığında macOS, Terminal'i denetleme izni ister.

Kaldırmak için: `./kaldir.sh`

## Nasıl çalışıyor?

```
Claude Code ── hook ──► yerel Unix soketi ──► Ajan Paneli
            ◄── claude agents --json ───────
```

Hook'lar değişiklikleri anında bildirir, `claude agents --json` ise açık oturumları listeler ve kaçan durumları düzeltir.

**Gizlilik:** Panel internete bağlanmaz. Olaylar yalnızca senin kullanıcının erişebildiği yerel bir soketten geçer ve diske yazılmaz.
Panel kapalıyken hook'lar hiçbir şey yapmadan çıkar.

## Bilinen sınırlar

- Bulut oturumları ve başka bilgisayarlardaki oturumlar görünmez.
- Tam pencereye gitme yalnızca macOS Terminal'de var; diğer uygulamalarda uygulamanın kendisi öne gelir.
- Claude masaüstü uygulamasında izin verdikten sonra ajan, komut bitene kadar "bekliyor" görünebilir.

## Geliştirme

`./build.sh` derler, `./test.sh` bütün testleri çalıştırır. Uygulamanın tamamı [main.swift](main.swift) içinde, bağımlılığı yok.

---

## English

**Ajan Paneli** ("Agent Panel") is a small native macOS panel that shows your Claude Code sessions live: which one is working, which one is done, and which one needs you. Collapse it and only the little characters stay on your desktop. Click one to jump to its exact Terminal window.

Requires macOS 14+, Claude Code and the Xcode Command Line Tools. Install with `./kur.sh`, remove with `./kaldir.sh`. The installer backs up `~/.claude/settings.json` before adding its hooks. Everything stays on your Mac: events go through a local Unix socket and nothing is sent over the network. The interface is in Turkish for now.

---

Bağımsız bir projedir; Anthropic ile bağlantısı yoktur. "Claude", Anthropic'in markasıdır.
*Independent project, not affiliated with Anthropic. "Claude" is a trademark of Anthropic.*

[MIT lisansı](LICENSE)
