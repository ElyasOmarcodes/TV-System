"""The class (``classroom.py``) as addresses of a FastAPI application."""

from fastapi import Depends, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response

from . import LANGS
from .classroom import PART, Refused, Room


def door(app, room: Room):
    """Puts the class on a FastAPI application."""
    app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

    @app.exception_handler(Refused)
    async def refused(_, e: Refused):
        return JSONResponse(dict(error=e.words), e.status)

    def me(request: Request) -> str:
        return room.enter(request.headers.get("x-key", ""))

    def owner(request: Request) -> str:
        room.only_owner(who := me(request))
        return who

    @app.get("/about")
    def about():
        return dict(name="sammaa-class", owner=room.owner_name)

    @app.get("/me")
    def mine(me=Depends(me)):
        return room.about(me)

    @app.post("/sound")
    def sound(q: dict, me=Depends(me)):
        langs = tuple(l for l in LANGS if l in (q.get("langs") or LANGS)) or LANGS
        job = room.desk.take(me, str(q.get("name") or "غږ"), int(q.get("size") or 0), langs, "mic" if q.get("from") == "mic" else "file")
        return dict(id=job["id"], part=PART)

    def state(job):
        return {k: job[k] for k in ("id", "name", "state", "got", "size", "done", "clips", "error") if k in job}

    @app.put("/sound/{key}")
    async def part(key: str, at: int, request: Request, me=Depends(me)):
        data = b""
        async for some in request.stream():
            data += some
            if len(data) > PART:
                raise Refused(413, "ټوټه ډېره لویه ده.")
        return state(room.desk.put(me, key, at, data))

    @app.get("/sound/{key}")
    def job(key: str, me=Depends(me)):
        return state(room.desk.get(me, key))

    @app.post("/radio")
    def radio(q: dict, me=Depends(me)):
        return room.more_radio(me, int(q.get("n") or 10), q.get("lang"))

    @app.get("/clips")
    def clips(state: str = "open", who: str = "", first: int = 0, n: int = 50, me=Depends(me)):
        return room.clips(me, who, tuple(s for s in state.split(",") if s in ("open", "waiting", "yes", "no")), max(0, first), n)

    @app.get("/clip/{key}/sound")
    def hear(key: str, me=Depends(me)):
        return Response(room.sound(me, key), media_type="audio/flac", headers={"Cache-Control": "private, max-age=86400"})

    @app.post("/clip/{key}")
    def correct(key: str, q: dict, me=Depends(me)):
        return room.correct(me, key, str(q.get("text") or ""), str(q.get("lang") or "ps"))

    @app.delete("/clip/{key}")
    def leave(key: str, me=Depends(me)):
        room.leave(me, key)
        return {}

    @app.post("/judge")
    def judge(q: dict, _=Depends(owner)):
        return room.judge(list(map(str, q.get("ids") or [])), q.get("who"), bool(q.get("yes")), str(q.get("note") or ""))

    @app.get("/people")
    def people(_=Depends(owner)):
        return room.all_people()

    @app.post("/people")
    def add(q: dict, _=Depends(owner)):
        return room.add_person(str(q.get("name") or ""))

    @app.post("/people/{key}")
    def change(key: str, q: dict, _=Depends(owner)):
        return room.change_person(key, q.get("on"), bool(q.get("new_code")))

    @app.delete("/people/{key}")
    def forget(key: str, _=Depends(owner)):
        return room.forget_person(key)

    @app.get("/training")
    def training(_=Depends(owner)):
        return room.training()

    @app.post("/training")
    def order(q: dict, _=Depends(owner)):
        return room.order(q.get("who"))

    @app.delete("/training")
    def cancel(_=Depends(owner)):
        return room.cancel()

    return app
