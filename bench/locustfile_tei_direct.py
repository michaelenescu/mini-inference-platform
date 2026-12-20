import random
from locust import HttpUser, between, task

TEXTS: list[str] = [f"test_value_{i}" for i in range (200)]

class TEIUser(HttpUser):
    # Pause time that locust will wait after a task on this user
    wait_time = between(0, 0.1)

    @task
    def ember(self):
        self.client.post("/embed", json={"inputs": random.choice(TEXTS)})