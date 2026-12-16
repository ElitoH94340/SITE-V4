# Bascule DNS IONOS → GitHub Pages (doublagetournezbobines.fr)

À appliquer **uniquement après** validation du déploiement `custom-domain` sur GitHub Actions.

## Ne pas modifier

- Tous les enregistrements **MX** (messagerie)
- Tout enregistrement **SPF**, **DKIM**, **DMARC** lié aux e-mails
- L’hébergement mutualisé IONOS (laisser en place comme sauvegarde)

## GitHub Pages — domaine personnalisé

Dans le dépôt GitHub : **Settings → Pages → Custom domain** → `doublagetournezbobines.fr`  
Attendre la vérification DNS, puis activer **Enforce HTTPS**.

### Option A — Apex `doublagetournezbobines.fr` (recommandé GitHub)

Remplacer ou ajouter (selon l’interface IONOS) **4 enregistrements A** pour `@` / domaine nu :

| Type | Nom / Hôte | Valeur |
|------|------------|--------|
| A | `@` | `185.199.108.153` |
| A | `@` | `185.199.109.153` |
| A | `@` | `185.199.110.153` |
| A | `@` | `185.199.111.153` |

Supprimer uniquement les anciens **A** / **AAAA** qui pointaient vers l’IP IONOS **pour le site web**, pas les MX.

### Sous-domaine `www`

| Type | Nom / Hôte | Valeur |
|------|------------|--------|
| CNAME | `www` | `elitoh94340.github.io` |

Dans GitHub, cocher la redirection apex ↔ `www` si proposé.

### Option B — ALIAS / ANAME (si IONOS le propose à l’apex)

| Type | Nom | Valeur |
|------|-----|--------|
| ALIAS ou ANAME | `@` | `elitoh94340.github.io` |

Conserver le CNAME `www` comme ci-dessus.

## Vérification

- `dig doublagetournezbobines.fr A` → IP GitHub Pages
- HTTPS valide sur `https://doublagetournezbobines.fr/`
- Formulaire contact (FormSubmit), vidéos (lecture + seek), toutes les pages

## Déploiements futurs

- Test sur `https://elitoh94340.github.io/SITE-V4/` : workflow **project-site** (push sur `Elliot` ou dispatch).
- Production domaine : workflow **custom-domain** (dispatch), puis push sur `main` une fois la bascule validée (voir `deploy.yml`).