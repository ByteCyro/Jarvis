from fastapi import FastAPI
from api.routes import router
from memory.store import initialize_memory
from permissions.manager import permission_manager

app = FastAPI(
    title="JARVIS",
    description="Local-first AI assistant backend",
    version="0.1.0",
)


@app.on_event("startup")
async def startup():
    initialize_memory()
    permission_manager.load_settings()


app.include_router(router)
