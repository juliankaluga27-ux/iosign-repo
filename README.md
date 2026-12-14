# Katalog IPA

Katalog pobiera pliki i metadane z GitHub Releases projektów wpisanych w `apps.json`. Nie publikuje plików o zgadywanych adresach. Wersje Legacy i Modern mają oddzielne źródła, ponieważ mogą dzielić identyfikator paczki.

Pliki `modern.json` i `legacy.json` używają udokumentowanego [formatu AltStore Classic](https://faq.altstore.io/developers/make-a-source). Zgodność z klientem nazywanym iOSign oczekuje na wskazanie działającego źródła lub dokumentacji konkretnego klienta. [Publiczny projekt EmilyCSh/IOSign](https://github.com/EmilyCSh/IOSign) publikuje mechanizm podpisywania pojedynczego IPA, bez importera źródeł katalogu.

GitHub Pages używa trybu GitHub Actions. Workflow sprawdza aktualizacje co godzinę i po zmianie konfiguracji. Lokalny test bez sieci: przygotuj fixture z listami wydań indeksowanymi nazwą repozytorium i uruchom `python3 generate.py --owner juliankaluga27-ux --fixture fixture.json`.
