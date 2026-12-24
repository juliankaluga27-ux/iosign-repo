# FlipWatch: instalacja

Potrzebujesz: iMaca z Xcode, iPhone’a (iOS 16+), Apple Watcha (watchOS 9+) i Flippera Zero.
Xcode musi być na tyle nowy, żeby obsługiwał wersję systemu na Twoim iPhonie i zegarku.

1. Zainstaluj **Xcode** z App Store i uruchom go raz. Gdy zapyta o składniki, zaznacz **iOS** i **watchOS**.
2. Rozpakuj ZIP i otwórz `FlipWatch.xcodeproj`.
3. Xcode > Settings > Accounts > **+** > Apple ID. Zaloguj się (darmowe konto wystarczy).
4. Kliknij niebieską ikonę **FlipWatch** na górze listy plików, potem zakładkę **Signing & Capabilities**.
   Dla **obu** pozycji na liście TARGETS (`FlipWatch` i `FlipWatch Watch App`) wybierz w polu **Team** swoje konto.
5. Podłącz iPhone’a kablem i zaufaj komputerowi. Włącz **Tryb dewelopera**:
   - iPhone: Ustawienia > Prywatność i ochrona > Tryb dewelopera
   - Zegarek: Ustawienia > Prywatność i ochrona > Tryb dewelopera
6. U góry Xcode wybierz schemat **FlipWatch** i swojego iPhone’a, naciśnij **▶**.
7. Jeśli iPhone zablokuje aplikację: Ustawienia > Ogólne > VPN i zarządzanie urządzeniem > zaufaj swojemu kontu.
8. Jeśli aplikacji nie ma na zegarku: aplikacja **Watch** na iPhonie > na dole **FlipWatch** > Zainstaluj.

## Pierwsze połączenie

1. Na Flipperze: Settings > Bluetooth > ON.
2. Zamknij oficjalną aplikację Flippera na iPhonie.
3. Otwórz FlipWatch na iPhonie, wybierz Flippera i wpisz kod z jego ekranu.
4. Otwórz FlipWatch na zegarku.

iPhone musi być w pobliżu Flippera, może leżeć w kieszeni. Nie wyrzucaj FlipWatch z listy ostatnich aplikacji.

## Gdy coś nie działa

- **Błąd „bundle identifier is not available”**: zakładka Build Settings projektu, pole `APP_ID`, wpisz inną nazwę, np. `com.twojanazwa.flipwatch`.
- **Aplikacja przestała się otwierać po tygodniu**: przy darmowym koncie Apple podpis wygasa po 7 dniach. Podłącz iPhone’a i naciśnij ▶ jeszcze raz.
- **Czerwony błąd w Xcode**: skopiuj jego treść i wklej do rozmowy z Claude.
