import random
from locust import HttpUser, task, between

TEXTS = [f"piece mecanique reference {i}" for i in range(200)]

class EmbedUser(HttpUser):
    wait_time = between(0, 0.1)

    @task
    def embed(self):
        self.client.post("/embed", json={"text": random.choice(TEXTS), "use_cache": random.choice([True, False])})