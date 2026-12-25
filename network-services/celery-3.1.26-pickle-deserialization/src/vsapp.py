import os

from celery import Celery

app = Celery("vsapp", broker=os.environ.get("CELERY_BROKER_URL", "redis://celery-redis:6379/0"))


@app.task
def add(x, y):
    return x + y
