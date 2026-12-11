# Emberbit (eski adı Clawd Notch) — Yol haritası (önem × etki sırası)

## Parça 1 — Güvenilirlik + en çok kullanılan özellikler
- [x] 1. Esc ile kesilen görevi algıla (transcript izleme) — oturum "çalışıyor"da takılı kalmasın
- [x] 2. Akıllı onay yönlendirme — terminal öndeyse izin terminalde sorulsun, değilse çentikte
- [x] 3. Debug uç noktası (`/state`) yalnızca `EMBERBIT_DEBUG=1` ile açık
- [x] 4. İzin kartında diff önizleme (Edit / MultiEdit / Write)
- [x] 5. Bitince özet — Claude'un son mesajı çentikte

## Parça 2 — Etkileşim
- [x] 6. Doğru terminal sekmesine atla (tty + AppleScript: Terminal, iTerm)
- [x] 7. Çentikten hızlı cevap — yazılan metin ilgili sekmeye gönderilir
- [x] 8. Global kısayollar (⌥⌘C aç/kapa, ⌘↩ izin ver, ⌘⌫ reddet)
- [x] 9. Çoklu monitör — ekran seçimi / fareyi takip et
- [x] 10. Alt ajan olaylarında durum titremesini engelle

## Parça 3 — Ayarlar ve bilgi
- [x] 11a. Kompakt adada Claude tarzı dönen yıldız + değişen fiiller (Levitating…, Pondering…)
- [x] 11. Ayarlar penceresi (zaman aşımı, sesler, ekran, boşta hover)
- [x] 12. Bağlam doluluğu / token göstergesi
- [x] 13. AskUserQuestion seçeneklerini çentikten yanıtla (önce test)
- [x] 14. macOS bildirim yedeği (ada görünmezken)
- [x] 15. settings.json anahtar sırasını koru

## Parça 4 — Ekstra
- [x] 16. Günlük istatistik (görev sayısı, süre, en çok kullanılan araçlar)
- [x] 17. Dağıtım: Developer ID imza + notarization rehberi / betiği

## Parça 5 — Sessizlik, limitler, performans
- [x] 18. Plan limitleri: 5 saatlik / 7 günlük kullanım yüzdesi + sıfırlanma zamanı (isteğe bağlı, Keychain'deki Claude Code oturumuyla)
- [x] 19. Akıllı susturma: o oturumun sekmesine zaten bakıyorsan ses/bildirim yok (sekme seviyesi, tty)
- [x] 20. Ekran kilitliyken sessiz + sessiz saatler
- [x] 21. Kısayolları değiştirebilme (ayarlarda kaydedici)
- [x] 22. CPU: ada görünmezken spinner/animasyonları duraklat, imleç yoklamasını seyrelt

## Parça 6 — Bilgi ve uzaktan
- [x] 23. Telefona push (ntfy) — bilgisayar başında değilken izin/soru gelince
- [x] 24. Son yanıt / kısa sohbet geçmişi (markdown) genişletilmiş görünümde
- [x] 25. Günlük token / tahmini maliyet (transcript usage) istatistik penceresinde
- [x] 26. Alt ajanlar için mini Clawd'lar
- [x] 27. Transcript'i artımlı oku (offset) + hook curl zaman aşımı denetimi

## Parça 7 — Kapsam
- [x] 28. Ghostty / Warp / kitty / tmux desteği (odak + cevap)
- [x] 29. Sparkle ile otomatik güncelleme
- [x] 30. Codex / Gemini CLI hook desteği
- [x] 31. Güvenilen araçlar için otomatik onay (YOLO listesi)
- [x] 32. İngilizce arayüz (yerelleştirme)

## Parça 8 — Yayın hazırlığı
### A. Karar (sen)
- [x] 33. Yeni isim: **Emberbit** (alan adı kontrolü kullanıcıda)
- [x] 34. Model: açık kaynak (MIT)
- [x] 35. Apple Developer Program: zaten üye
### B. Test (sen, 3-7 gün günlük kullanım)
- [ ] 36. Parça 5-7 özelliklerini gerçek kullanımda dene, hataları not et (ntfy, otomatik onay, plan limitleri, kısayollar, dil, son yanıt, mini Clawd'lar, Codex)
- [ ] 37. Bulunan hataları düzelt
### C. Marka ve kod hazırlığı
- [x] 38. Yeni isme geçiş: uygulama adı, bundle id (io.github.<kullanıcı>.<isim>), Info.plist, scripts, UI metinleri, UserDefaults göçü
- [x] 39. Kendi maskotunu çiz/çizdir (Clawd yerine) + uygulama ikonu (.icns)
- [x] 40. "Anthropic ile bağlantılı değildir" notu (README + Hakkında)
- [x] 41. Sürüm 1.0.0, LICENSE dosyası, git init + .gitignore (.build, build, dist)
- [x] 42. Gizlilik/güvenlik metni: Keychain okuma, ağ istekleri (yalnızca api.anthropic.com, ntfy, güncelleme), otomatik onay uyarısı, resmî olmayan endpoint notu
### D. İmza ve paketleme
- [x] 43. Developer ID Application sertifikası oluştur, keychain'e kur
- [x] 44. notarytool profili: xcrun notarytool store-credentials emberbit
- [x] 45. Sparkle anahtarı (generate_keys), SUPublicEDKey + SUFeedURL (GitHub Pages) doldur
- [ ] 46. release.sh ile imzalı + notarize DMG + appcast.xml üret; temiz bir Mac/kullanıcıda kurulum testi (Gatekeeper uyarısı yok mu?)
### E. Yayın
- [x] 47. GitHub deposu: İngilizce README, ekran görüntüleri, demo GIF, kurulum adımları
- [ ] 48. GitHub Release v1.0.0 (DMG) + GitHub Pages'te appcast.xml
- [ ] 49. Homebrew tap (kendi deposu): brew install --cask <kullanıcı>/tap/<isim>
- [ ] 50. Sparkle güncellemesini uçtan uca dene (1.0.0 → 1.0.1)
### F. Duyuru ve sonrası
- [ ] 51. Duyuru: r/ClaudeAI, X, Show HN; sonra Product Hunt
- [x] 52. Issue şablonları, geri bildirim takibi; yeterli ilgi olunca resmî homebrew-cask başvurusu
