# PILOT_DATA.md — Structure des données pilote

## Vue d'ensemble

Phase pilote : 10 seniors, chacun avec 1 à 3 aidants.
Total estimé : ~25 comptes aidants à créer.

## Fichier de données : config/pilot_data.json

Claude Code doit lire et utiliser `config/pilot_data.json` pour :
1. Créer les topics Ntfy (un par senior)
2. Créer les comptes aidants
3. Assigner les permissions

### Structure du fichier JSON

```json
{
  "seniors": [
    {
      "id": 1,
      "prenom": "Roger",
      "nom": "Dupont",
      "adresse": "12 rue des Lilas, Paris 75011",
      "device_id": "sensor-001",
      "topic": "alerte-roger-1",
      "aidants": [
        {
          "id": "a1",
          "prenom": "Marie",
          "nom": "Dupont",
          "email": "marie.dupont@example.com",
          "telephone": "+33612345678",
          "relation": "fille"
        },
        {
          "id": "a2",
          "prenom": "Jean",
          "nom": "Dupont",
          "email": "jean.dupont@example.com",
          "telephone": "+33687654321",
          "relation": "fils"
        }
      ]
    },
    {
      "id": 2,
      "prenom": "Helene",
      "nom": "Martin",
      "adresse": "8 avenue des Roses, Lyon 69003",
      "device_id": "sensor-002",
      "topic": "alerte-helene-2",
      "aidants": [
        {
          "id": "a3",
          "prenom": "Sophie",
          "nom": "Martin",
          "email": "sophie.martin@example.com",
          "telephone": "+33698765432",
          "relation": "fille"
        }
      ]
    }
  ]
}
```

## Données pilote complètes (à remplir par le technicien)

Le fichier `config/pilot_data.json` contient des données placeholder.
Le technicien doit remplacer les données exemple par les vraies informations
avant de lancer `scripts/provision_users.py`.

### Règles de remplissage

| Champ         | Règle                                                       |
|---------------|-------------------------------------------------------------|
| `id`          | Entier séquentiel unique, ne jamais réutiliser              |
| `prenom`      | Prénom réel, avec accents si besoin (ex: Hélène)            |
| `topic`       | Calculé auto : `alerte-{prenom_lower_no_accent}-{id}`       |
| `device_id`   | Identifiant physique du capteur IoT installé                |
| `email`       | Email valide de l'aidant — recevra le mail de credentials   |
| `telephone`   | Format international E.164 (+336XXXXXXXX)                   |

### Génération automatique du topic

Le script `provision_users.py` calcule automatiquement le topic :
```python
import unicodedata, re

def slugify(text):
    # Supprimer accents
    text = unicodedata.normalize('NFD', text)
    text = ''.join(c for c in text if unicodedata.category(c) != 'Mn')
    # Minuscules, remplacer espaces par tirets
    text = re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')
    return text

# Exemple : "Hélène" → "helene"
topic = f"alerte-{slugify(senior['prenom'])}-{senior['id']}"
# → "alerte-helene-2"
```

## Comptes créés par provision_users.py

Pour chaque senior, le script crée :
- Le topic Ntfy (logique, pas d'action CLI requise — Ntfy crée le topic à la première publication)

Pour chaque aidant unique (dédupliqué par email), le script crée :
- Un compte Ntfy avec `ntfy user add`
- Les permissions en `read-only` sur chaque topic des seniors qu'il suit
- Un mot de passe aléatoire stocké temporairement pour l'envoi du mail

### Gestion des aidants partagés entre plusieurs seniors

Un même aidant peut surveiller plusieurs seniors. Le script gère ce cas :

```json
{
  "seniors": [
    {
      "id": 1, "prenom": "Roger",
      "aidants": [{"email": "marie@ex.com"}, {"email": "jean@ex.com"}]
    },
    {
      "id": 3, "prenom": "Pierre",
      "aidants": [{"email": "jean@ex.com"}]  ← jean surveille aussi Pierre
    }
  ]
}
```

Le script créera jean@ex.com UNE SEULE FOIS et lui assignera les deux topics :
```bash
ntfy access jean.dupont alerte-roger-1  read-only
ntfy access jean.dupont alerte-pierre-3 read-only
```

## Résultat attendu après provision

```
Comptes créés : ~25 aidants
Topics actifs : 10 (un par senior)
Mails envoyés : 25 (un par aidant avec ses credentials)
Fichier log   : scripts/provision_log.json (horodatage + statut par aidant)
```

## Vérification post-provision

```bash
# Lister tous les utilisateurs créés
docker exec ntfy ntfy user list

# Vérifier les accès de Marie sur Roger
docker exec ntfy ntfy access marie.dupont

# Résultat attendu :
# marie.dupont: alerte-roger-1 (read-only)
# marie.dupont: alerte-helene-2 (read-only)
```
