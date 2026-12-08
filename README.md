# CCQ (Check if your client qualifies for legal aid)
[![Ministry of Justice Repository Compliance Badge](https://github-community.service.justice.gov.uk/repository-standards/api/laa-check-client-qualifies/badge)](https://github-community.service.justice.gov.uk/repository-standards/laa-check-client-qualifies)

CCQ is a Rails application used by legal aid providers to check client eligibility.

CCQ acts as a front end for [CFE Civil](https://github.com/ministryofjustice/cfe-civil), which contains the core civil legal aid eligibility logic.

Standalone mode serves https://check-your-client-qualifies-for-legal-aid.service.gov.uk/

## Running modes

CCQ supports two modes:
- `CCQ_MODE=standalone` - full service journey (**default**)
- `CCQ_MODE=embedded` - journey fragment for host services

In embedded mode, CCQ saves the CFE assessment to the host before showing
either the early or end-of-journey results page. The final "Save and continue"
button returns to the host and deletes the temporary journey from Redis (which
otherwise expires after 12 hours). Re-entering from the host rebuilds that
journey from the latest assessment saved to the host.

When running in embedded mode, you can override the layout used by embedded controllers:
- `CCQ_EMBEDDED_LAYOUT=application` - default embedded layout
- `CCQ_EMBEDDED_LAYOUT=<layout_path>` - use `app/views/layouts/<layout_path>.html.*` (for namespaced layouts, use `/`, for example `rcw/application`)
- `HOST_SERVICE_SESSION_COOKIES=<cookie_names>` - comma-separated host session cookie names used to isolate embedded journeys

The host-service layout (`rcw/application`) uses the host service's same-origin
`/js/analytics.js` script when its `GTM_CONTAINER_ID`, `GA4_MEASUREMENT_ID`
and `ANALYTICS_ENVIRONMENT` settings are supplied. CCQ receives these as
`HOST_SERVICE_GTM_CONTAINER_ID`, `HOST_SERVICE_GA4_MEASUREMENT_ID` and
`HOST_SERVICE_ANALYTICS_ENVIRONMENT`. The environment must be `uat`, `staging`
or `production`. The host service supplies the same settings to both
applications. Local defaults leave them unset.

The script reads the consent state supplied from `optional_cookie_choice`.
The host service owns consent, the cookies page and browser analytics
behaviour. Embedded CCQ only includes the script and a footer link to the
host service's cookie consent page.

Standalone CCQ continues to use `GOOGLE_TAG_MANAGER_ID` unchanged.

## Dependencies
### Runtime versions
- Ruby version is declared in `.ruby-version`
- Rails `8.1.2`

### System packages
- PostgreSQL
- Yarn
- pdftk
- Redis (required for `embedded` mode)

#### Install system packages on macOS with Homebrew
```bash
brew install postgresql@17 yarn redis
brew services start postgresql@17
brew services start redis
```

Install `pdftk` separately (for example from pdflabs).

## Setup
#### Install gems and JavaScript dependencies
```bash
bundle install
yarn install
yarn build
yarn build:css
```

#### Create and migrate databases
```bash
bundle exec rails db:create
bundle exec rails db:migrate:with_data
bundle exec rails db:migrate:with_data RAILS_ENV=test
```

#### Enable local dev cache if needed
```bash
bundle exec rails dev:cache
```

#### Create local env file
```bash
cp .env.sample .env.development
```

## Run locally
#### Start Rails directly
```bash
bundle exec rails s
```

#### Run the dev process manager (auto rebuilds CSS/JS)
```bash
bin/dev
```

`bin/dev` rebuilds JS and CSS on change, but the output is more verbose and can make debugging with breakpoints harder.

#### Run in embedded mode
```bash
CCQ_MODE=embedded bin/dev
```

#### Run in embedded mode with a host-specific layout
```bash
CCQ_MODE=embedded CCQ_EMBEDDED_LAYOUT=rcw/application bin/dev
```

## Run with Docker Compose
The docker compose configuration is designed to enable you to run both standalone and embedded mode versions of CCQ side by side using the same underlying image.

`docker-compose.yml` composes `docker-compose.embedded.yml` and `docker-compose.standalone.yml` together with a local nginx and host-service stub for testing embedded mode in isolation. Other repos (e.g. RCW) include `docker-compose.embedded.yml` directly, supplying their own host service instead of the stub.

The local WireMock stack uses `service.sid`; nginx supplies a local value when the browser has no host session cookie. Set `HOST_SERVICE_SESSION_COOKIES` when composing CCQ with a real host service.

#### Build the app image used by `docker-compose.yml`
```bash
make build
```

#### Run standalone mode (app + postgres + migrator)
```bash
docker compose up ccq-standalone
```
http://localhost:3001

#### Run embedded mode (nginx + app + redis + host service stub)
```bash
docker compose up nginx
```
http://localhost:8080/cases/1234/eligibility

## Test commands
The test setup for CCQ is complex. For more detail, see [Testing](docs/testing.md).

#### Run full spec suite (standalone default)
```bash
bundle exec rspec
```

#### Run embedded-mode tests
```bash
CCQ_MODE=embedded bundle exec rspec
```

#### Run end-to-end tagged specs
```bash
bundle exec rspec -t end2end
```

#### Run CI-equivalent coverage collation
```bash
make test-ci-coverage
```

## Additional documentation
Context and implementation details can be found in the `docs` folder:
- [Testing guide](docs/testing.md)
- [Feature flags](docs/feature-flags.md)
- [PDF generation and Puppeteer](docs/pdf-generation.md)
- [Architecture notes](docs/architecture.md)
- [Deployment and operations](docs/deployment-and-operations.md)
- [Contributing conventions](docs/contributing.md)