import json


def frame(i, msg):
    return "3:::" + json.dumps(
        {
            "id": i,
            "url": "/ok",
            "body": json.dumps({"resourceType": "NewMessage", "resource": msg}),
        }
    )


msg = dict(
    conversationid="B",
    id="201",
    messagetype="Text",
    content="New message",
    originalArrivalTime="200",
    clientmessageid="200_0",
    **{"from": "8:orgid:other"},
)
receipt = {
    "conversationid": "B",
    "messagetype": "ThreadActivity/MemberConsumptionHorizonUpdate",
    "content": json.dumps({"user": "8:orgid:me", "consumptionhorizon": "100;150;1"}),
}
frames = ",\n".join(
    json.dumps(x) for x in [frame(1, msg), "", frame(2, msg), "", frame(3, receipt), ""]
)
