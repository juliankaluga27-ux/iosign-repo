# Katalog IPA

Katalog pobiera pliki i metadane z GitHub Releases projektów wpisanych w `apps.json`. Nie publikuje plików o zgadywanych adresach. Wersje Legacy i Modern mają oddzielne źródła, ponieważ mogą dzielić identyfikator paczki.

Pliki `modern.json` i `legacy.json` używają udokumentowanego [formatu AltStore Classic](https://faq.altstore.io/developers/make-a-source). Zgodność z klientem nazywanym iOSign oczekuje na wskazanie działającego źródła lub dokumentacji konkretnego klienta. [Publiczny projekt EmilyCSh/IOSign](https://github.com/EmilyCSh/IOSign) publikuje mechanizm podpisywania pojedynczego IPA, bez importera źródeł katalogu.

## Orbita Arcade

Na iPhonie lub iPadzie z iOS 11 lub nowszym dodaj w Feather, KSign, ESign, AltStore lub SideStore źródło `https://juliankaluga27-ux.github.io/iosign-repo/modern.json` i wybierz Orbita Arcade. Aplikacja, przez którą instalujesz, podpisze plik Twoim certyfikatem.

## Strażnik Panel

Panel admina i opiekuna Strażnika (iOS 14+) jest w źródle `https://juliankaluga27-ux.github.io/iosign-repo/modern.json`. Plik IPA pochodzi z wydań repozytorium [Straznik](https://github.com/juliankaluga27-ux/Straznik/releases) i jest niepodpisany, więc podpisuje go aplikacja, przez którą instalujesz.

## TrollApps

[TrollApps 2.0 i nowsze](https://github.com/TheResonanceTeam/TrollApps/releases) obsługują źródła AltStore. Na urządzeniu z działającym TrollStore dodaj w TrollApps adres `https://juliankaluga27-ux.github.io/iosign-repo/modern.json`. Orbita Modern od wersji 3.4 wymaga iOS lub iPadOS 11 lub nowszego (starsze wydania: 15), a urządzenie nadal musi mieć wersję systemu obsługiwaną przez TrollStore.

GitHub Pages używa trybu GitHub Actions. Workflow sprawdza aktualizacje co godzinę i po zmianie konfiguracji. Lokalny test bez sieci: przygotuj fixture z listami wydań indeksowanymi nazwą repozytorium i uruchom `python3 generate.py --owner juliankaluga27-ux --fixture fixture.json`.
