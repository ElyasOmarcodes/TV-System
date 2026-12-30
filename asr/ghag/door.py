"""The class (``classroom.py``) as addresses of a FastAPI application."""

from fastapi import Depends, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response

from .classroom import PART, RIGHTS, Refused, Room, spelled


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

    def who_may(right: str):
        """Whoever asks, if the owner lets him do this."""
        def check(request: Request) -> str:
            room.need(who := me(request), right)
            return who

        return check

    @app.get("/about")
    def about():
        return dict(name="sammaa-class", owner=room.owner_name, can=room.can)

    @app.get("/me")
    def mine(tz: int = 0, me=Depends(me)):
        return room.about(me, tz)

    @app.post("/sound")
    def sound(q: dict, me=Depends(me)):
        return dict(id=room.take(me, q)["id"], part=PART)

    def state(job):
        return {k: job[k] for k in ("id", "name", "state", "got", "size", "done", "clips", "error", "heard", "words") if k in job}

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
    def clips(state: str = "open", who: str = "", first: int = 0, n: int = 50, q: str = "", lang: str = "", kind: str = "", about: str = "", sort: str = "",
              by: str = "", pack: str = "", me=Depends(me)):
        states = tuple(s for s in state.split(",") if s in ("open", "waiting", "yes", "no"))
        return room.clips(me, who, states, max(0, first), n, q[:100], lang, kind, about, sort, by, pack)

    @app.get("/clip/{key}/sound")
    def hear(key: str, me=Depends(me)):
        return Response(room.sound(me, key), media_type="audio/flac", headers={"Cache-Control": "private, max-age=86400"})

    @app.get("/clip/{key}/words")
    def words(key: str, me=Depends(me)):
        return dict(at=room.words(me, key))

    @app.post("/clip/{key}")
    def correct(key: str, q: dict, me=Depends(me)):
        return room.correct(me, key, str(q.get("text") or ""), str(q.get("lang") or "ps"))

    @app.delete("/clip/{key}")
    def leave(key: str, me=Depends(me)):
        room.leave(me, key)
        return {}

    @app.post("/clip/{key}/cut")
    def shorten(key: str, q: dict, me=Depends(me)):
        return room.cut(me, key, float(q.get("from") or 0), float(q.get("to") or 1e9))

    @app.post("/spell")
    def spell(q: dict, _=Depends(me)):
        return dict(words=spelled(str(q.get("text") or "")[:2000], str(q.get("lang") or "ps")))

    @app.get("/lines")
    def lines(n: int = 20, lang: str = "", every: bool = False, me=Depends(me)):
        if every:
            room.need(me, "lines")
            return room.all_lines()
        return room.some_lines(me, n, lang)

    @app.post("/lines")
    def add_lines(q: dict, _=Depends(who_may("lines"))):
        return room.add_lines(str(q.get("text") or "")[:400_000], str(q.get("lang") or "ps"))

    @app.delete("/lines")
    def drop_lines(q: dict, _=Depends(who_may("lines"))):
        return room.drop_lines(list(map(str, q.get("ids") or [])))

    @app.post("/leave")
    def leave_many(q: dict, _=Depends(owner)):
        return room.leave_many(list(map(str, q.get("ids") or [])))

    @app.get("/overview")
    def overview(tz: int = 0, _=Depends(who_may("people"))):
        return room.overview(tz) | dict(rules=room.all_rules())

    @app.post("/class")
    def rules(q: dict, _=Depends(owner)):
        return room.set_rules(q)

    @app.get("/queue")
    def queue(me=Depends(who_may("judge"))):
        return room.queue(me)

    @app.get("/review")
    def review(who: str = "", n: int = 60, me=Depends(who_may("judge"))):
        return room.review(me, who, n)

    @app.delete("/review")
    def free(me=Depends(who_may("judge"))):
        room.free(me)
        return {}

    @app.post("/judge")
    def judge(q: dict, me=Depends(who_may("judge"))):
        seen = q.get("seen")
        return room.judge(list(map(str, q.get("ids") or [])), q.get("who"), bool(q.get("yes")), str(q.get("note") or ""), me,
                          seen if isinstance(seen, dict) else None)

    @app.get("/people")
    def people(tz: int = 0, me=Depends(who_may("people"))):
        return room.all_people(tz, me)

    @app.post("/people")
    def add(q: dict, _=Depends(who_may("people"))):
        return room.add_person(str(q.get("name") or ""))

    @app.post("/people/{key}")
    def change(key: str, q: dict, me=Depends(who_may("people"))):
        return room.change_person(key, q.get("on"), bool(q.get("new_code")), q.get("name"), {r: q.get(r) for r in RIGHTS}, me)

    @app.delete("/people/{key}")
    def forget(key: str, _=Depends(owner)):
        return room.forget_person(key)

    @app.get("/training")
    def training(_=Depends(who_may("train"))):
        return room.training()

    @app.post("/training")
    def order(q: dict, _=Depends(who_may("train"))):
        return room.order(q.get("who"))

    @app.delete("/training")
    def cancel(_=Depends(who_may("train"))):
        return room.cancel()

    return app
