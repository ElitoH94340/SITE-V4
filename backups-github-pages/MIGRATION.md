# Migration GitHub Pages + doublagetournezbobines.fr

## État (décembre 2026)

- **Branche par défaut GitHub** : `Elliot`
- **Preview** : `https://elitoh94340.github.io/SITE-V4/` (build `project-site`, basePath `/SITE-V4`)
- **Production cible** : `https://doublagetournezbobines.fr/` (build `custom-domain`, basePath vide, fichier `out/CNAME`)

## Déploiement manuel (Actions)

1. GitHub → **Actions** → **Deploy to GitHub Pages** → **Run workflow**
2. Branche `Elliot` (ou `main`)
3. **deploy_target** :
   - `project-site` : valider la version complète sans toucher au DNS
   - `custom-domain` : publier pour le domaine perso (après validation)

Les pushes sur `Elliot` et `main` déclenchent automatiquement un déploiement **project-site** uniquement.

Après bascule DNS validée, modifier `deploy.yml` pour que les pushes sur `main` utilisent `custom-domain` (ou lancer en dispatch).

## Builds locaux (PowerShell)

```powershell
$env:GITHUB_PAGES='true'; pnpm build                    # preview /SITE-V4
$env:GITHUB_PAGES='true'; $env:GITHUB_PAGES_CUSTOM_DOMAIN='true'; pnpm build  # domaine racine
```

Voir `DNS-IONOS.md` pour la bascule DNS (ne pas toucher aux MX).