.RECIPEPREFIX = >
DC = docker compose -f deploy/compose.yml
IMAGE ?= prodfire-app:local

up:
> $(DC) up -d --build --wait
down:
> $(DC) down
ps:
> $(DC) ps
test:
> docker run --rm -e PYTHONDONTWRITEBYTECODE=1 -v "$(CURDIR)/app:/src" -w /src python:3.12-slim sh -c "pip install -q -r requirements.txt && python -m pytest -q -p no:cacheprovider"
deploy:
> ./deploy/deploy.sh $(IMAGE)
canary:
> ./deploy/canary.sh $(IMAGE)
restore-drill:
> ./chaos/restore_drill.sh
