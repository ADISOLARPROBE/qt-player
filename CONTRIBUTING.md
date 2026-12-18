# Contributing to QT Player

Contributions, bug reports, and feature ideas are welcome!

## Development Workflow

1. **Fork & Branch**: Create a descriptive branch from `main` (e.g., `feat/offline-downloads` or `fix/lyrics-sync`).
2. **Keep Secrets Out of Git**: Never commit `.env`, `android/key.properties`, `*.jks`, or personal API keys. Use `backend/.env.example` as a template.
3. **Verify Before Opening a PR**:
   - **Flutter**:
     ```bash
     flutter pub get
     flutter analyze lib test
     flutter test --no-pub
     ```
   - **Backend** (if modified):
     ```bash
     cd backend
     npm install
     npx prisma generate
     npm run build
     ```
4. **Code Style**:
   - Follow `analysis_options.yaml` (`flutter_lints`).
   - Keep business logic in `lib/data/` services/providers and out of UI widgets.
   - Ensure layouts work cleanly on narrow `360x780` viewports without `RenderFlex` overflows.
