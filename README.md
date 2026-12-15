# setup-magento-module

Composite GitHub Action that bootstraps a disposable Magento 2 project on the
runner and installs your module into it via a composer path repository.

Magento module repositories contain only module code — no project around it.
This action builds that project in CI so Magento-dependent tooling can run,
and makes it trivial to test against a matrix of PHP and Magento versions.

## Where Magento is downloaded from

The action picks the source for you:

| You set | Magento comes from |
|---|---|
| Nothing | The public mirror `https://mirror.mage-os.org/` — no account or secrets needed |
| `magento-package: mage-os/project-community-edition` | `https://repo.mage-os.org/`, the public Mage-OS repository |
| `composer-auth-user` and `composer-auth-pass` | `https://repo.magento.com/`, the official repository |
| `repository-url` | That repository. The two auth inputs are used as its user name and password when set (they are never sent to the two public Mage-OS addresses) |

### Without access keys

Leave the two auth inputs out and the action uses the
[Mage-OS mirror](https://mirror.mage-os.org/), a free public copy of
the Magento Open Source packages:

```yaml
- uses: magebitcom/setup-magento-module-action@v1
  id: magento
  with:
    magento-version: "2.4.7-p3"
    php-version: "8.3"
```

Good to know about the mirror:

- It is run by the Mage-OS community, not by Adobe.
- It only has Magento Open Source. Adobe Commerce and paid Marketplace
  extensions still need access keys.
- A brand-new Magento release can take a short while to show up there.

Pull requests from forks never receive your secrets, so they use the mirror on
their own — the same workflow works for both.

### With repo.magento.com access keys

Add your [repo.magento.com access keys](https://commercemarketplace.adobe.com/customer/accessKeys/)
as repository (or organization) secrets and pass them to the action:

- `MAGENTO_AUTH_USER` — public key
- `MAGENTO_AUTH_PASS` — private key

### With your own repository

Set `repository-url` to any composer repository that has the Magento packages,
for example a private mirror. Add the two auth inputs if it needs a login.

```yaml
- uses: magebitcom/setup-magento-module-action@v1
  with:
    magento-version: "2.4.7-p3"
    php-version: "8.3"
    repository-url: https://composer.example.com/
    composer-auth-user: ${{ secrets.COMPOSER_USER }}
    composer-auth-pass: ${{ secrets.COMPOSER_PASS }}
```

### Adobe Commerce and Mage-OS

`magento-package` picks what gets installed. The default is Magento Open Source.

```yaml
# Adobe Commerce — needs access keys with a Commerce licence
- uses: magebitcom/setup-magento-module-action@v1
  with:
    magento-package: magento/project-enterprise-edition
    magento-version: "2.4.7-p3"
    php-version: "8.3"
    composer-auth-user: ${{ secrets.MAGENTO_AUTH_USER }}
    composer-auth-pass: ${{ secrets.MAGENTO_AUTH_PASS }}

# Mage-OS — public, no access keys. Note that Mage-OS has its own version numbers
- uses: magebitcom/setup-magento-module-action@v1
  with:
    magento-package: mage-os/project-community-edition
    magento-version: "1.0.5"
    php-version: "8.3"
```

## Usage

```yaml
jobs:
  ci:
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        include:
          - { magento: "2.4.8-latest", php: "8.4" }
          - { magento: "2.4.7-latest", php: "8.3" }
          - { magento: "2.4.6-p8", php: "8.2" }
    steps:
      - uses: actions/checkout@v7

      - uses: magebitcom/setup-magento-module-action@v1
        id: magento
        with:
          magento-version: ${{ matrix.magento }}
          php-version: ${{ matrix.php }}
          composer-auth-user: ${{ secrets.MAGENTO_AUTH_USER }}
          composer-auth-pass: ${{ secrets.MAGENTO_AUTH_PASS }}

      # Start PHPUnit from this folder: Magento's test setup looks for its report settings there
      - name: Unit tests
        working-directory: ${{ steps.magento.outputs.project-path }}/dev/tests/unit
        run: ../../../vendor/bin/phpunit -c phpunit.xml.dist "${{ steps.magento.outputs.module-path }}/Test/Unit"

      - name: PHPStan
        working-directory: ${{ steps.magento.outputs.project-path }}
        run: vendor/bin/phpstan analyse "${{ steps.magento.outputs.module-path }}"

      - name: PHPCS
        working-directory: ${{ steps.magento.outputs.project-path }}
        run: vendor/bin/phpcs --standard=Magento2 "${{ steps.magento.outputs.module-path }}"
```

## Always test the newest patch

Write `-latest` instead of a patch number and the action installs the newest
release of that line, so the workflow does not need a change for every patch.

| `magento-version` | Installs |
|---|---|
| `2.4.7-p3` | Exactly 2.4.7-p3 |
| `2.4.7-latest` | The newest 2.4.7 release (2.4.7, 2.4.7-p1, 2.4.7-p2 …) |
| `2.4-latest` | The newest 2.4 release |
| `latest` | The newest release of all |

Beta and other test releases are never picked. The `magento-version` output
tells you which exact version was installed.

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `php-version` | yes | — | PHP version for the runner (e.g. `8.3`) |
| `magento-version` | yes | — | Version of the project package: exact (`2.4.7-p3`) or newest of a line (`2.4.7-latest`, `2.4-latest`, `latest`) |
| `magento-package` | no | `magento/project-community-edition` | Project package to install — `magento/project-enterprise-edition` for Adobe Commerce, `mage-os/project-community-edition` for Mage-OS |
| `composer-auth-user` | no | — | repo.magento.com public key, or the user name for `repository-url`. Set both auth inputs or neither |
| `composer-auth-pass` | no | — | repo.magento.com private key, or the password for `repository-url` |
| `repository-url` | no | see [above](#where-magento-is-downloaded-from) | Composer repository Magento is installed from (must start with `https://`) |
| `module-path` | no | `${{ github.workspace }}` | Path to the module checkout |
| `project-path` | no | `${{ runner.temp }}/magento` | Where the Magento project is created (must be outside `module-path`) |
| `composer-version` | no | `2` | Composer major version |
| `php-extensions` | no | Magento's required extensions | PHP extensions passed to setup-php (comma-separated, replaces the default list) |
| `php-tools` | no | — | Extra tools passed to setup-php (comma-separated, appended after composer) |
| `php-ini-values` | no | — | ini-values passed to setup-php (e.g. `memory_limit=-1`) |
| `php-coverage` | no | `none` | Coverage driver passed to setup-php (`none`, `xdebug` or `pcov`) |
| `extra-packages` | no | — | Additional composer packages installed as dev requirements of the project, whitespace-separated (e.g. `phpstan/phpstan:^1.10 mockery/mockery`) |
| `cache` | no | `true` | Built-in composer package caching |

## Outputs

| Output | Description |
|---|---|
| `project-path` | Absolute path of the created Magento project — use as `working-directory` for tool steps |
| `module-path` | Absolute path of your module inside the project's `vendor/` — point phpunit/phpstan/phpcs at it |
| `repository-url` | Composer repository Magento was installed from |
| `magento-version` | Exact version that was installed (e.g. `2.4.7-p10` when `2.4.7-latest` was asked for) |

## How it installs your module

The checked-out module is registered as a composer **path repository** in the
freshly created project and required at `@dev`. A single `composer update`
then resolves Magento core, your module, and your module's own dependencies
together — so an incompatible `magento/framework` constraint or a broken
`composer.json` fails CI with a solver error before any test runs.

No database is installed and `bin/magento setup:install` never runs — unit
tests and static analysis don't need them.

## License

MIT
