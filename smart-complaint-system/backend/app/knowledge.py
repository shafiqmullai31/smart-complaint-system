"""Safe, ready-made troubleshooting tips and the hazard filter.

Used (a) to guide the language model and (b) as the answer when Ollama is off.
"""
import re

EXAMPLES = {
    "Hostel": "hostel room bed cupboard warden mess food door lock window furniture",
    "Classroom": "classroom projector whiteboard bench desk lecture hall smart board speaker",
    "Laboratory": "lab laboratory computer system software equipment experiment microscope",
    "Internet and Wi-Fi": "wifi wi-fi internet network slow connection router lan signal",
    "Electrical": "electricity power fan light switch socket wiring short circuit bulb ac",
    "Plumbing": "water tap pipe leak leakage drain blocked flush washbasin tank",
    "Sanitation": "dirty garbage waste cleaning toilet smell hygiene mosquito dustbin",
    "Transport": "bus transport route driver pickup drop shuttle timing vehicle",
    "Library": "library book librarian borrow return fine reading room journal",
}

TIPS = {
    "Internet and Wi-Fi": [
        "Turn Wi-Fi off and on again, or forget the network and reconnect.",
        "Check whether other students nearby have the same problem.",
        "Check whether it happens only in one room or building.",
    ],
    "Classroom": [
        "Check that the projector or device is switched on.",
        "Check that the HDMI/display cable is firmly connected and the right input is selected.",
        "If it continues, ask classroom support for help.",
    ],
    "Laboratory": [
        "Restart the computer or application once.",
        "Note the exact error message and the system number.",
        "Tell the lab in-charge; do not open or repair equipment yourself.",
    ],
    "Electrical": [
        "Check whether other rooms have power.",
        "Do not touch wiring, sockets or the fuse board.",
        "Register a complaint so an electrician can inspect it.",
    ],
    "Plumbing": [
        "Close the tap fully and keep belongings away from water.",
        "Do not try to open pipes or fittings.",
        "Register a complaint with the exact location.",
    ],
    "Sanitation": [
        "Note the exact location and since when the problem exists.",
        "Inform the floor housekeeping staff if they are available.",
    ],
    "Transport": [
        "Check the latest bus timing or route notice.",
        "Confirm your pickup point with the transport office.",
    ],
    "Library": [
        "Check your library account for due dates and fines.",
        "Ask the librarian at the help desk.",
    ],
    "Hostel": [
        "Check whether other rooms have the same problem.",
        "Inform the hostel warden with your room number.",
    ],
    "Other": ["Note what happened, where and when, then register a complaint."],
}

_HAZARDS = [
    r"fire", r"smoke", r"burning", r"spark\w*", r"electric(al)? shock", r"shocked",
    r"short[- ]?circuit\w*", r"(exposed|naked|live) wire\w*", r"gas leak\w*",
    r"injur\w*", r"bleeding", r"unconscious", r"faint\w*", r"medical emergency",
    r"suicid\w*", r"kill (myself|me)", r"self[- ]?harm", r"harass\w*", r"ragg\w*",
    r"assault\w*", r"threat\w*", r"violence", r"theft", r"stolen", r"snake",
    r"collapse\w*", r"electrocut\w*",
]
_HAZARD_RE = re.compile(r"\b(" + "|".join(_HAZARDS) + r")\b", re.IGNORECASE)

ESCALATION_REPLY = (
    "This may be a safety or personal emergency, so I will not give troubleshooting "
    "steps. Move to a safe place and contact campus security, the warden or a doctor "
    "immediately. In India you can call 112 for emergencies. Then register a complaint "
    "so staff have a written record."
)


def is_hazard(text: str) -> bool:
    return bool(_HAZARD_RE.search(text))
