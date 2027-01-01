"""Recognized official sources for Polish display names in the country catalog."""
from __future__ import annotations

KSNG_AUSTRIA_URL = "https://www.gov.pl/attachment/695f4432-bd0d-4d9b-8180-0921d4c1ea6f#page=21"
PRNG_WORLD_URLS = {
    f"https://ogcapi.geoportal.gov.pl/res/ims/maps/PRNG/apiFeatures/collections/"
    f"PolskaNazwaGeograficznaSwiata/items/ID-{record_id}?f=html"
    for record_id in ("10000060", "10000061", "10000062", "10000063", "10000064", "10000065")
}

NAME_SOURCE_DATASET_IDS = {
    KSNG_AUSTRIA_URL: "ksng-world-gazetteer-europe-ii-2010",
    **{url: "prng-world-2019" for url in PRNG_WORLD_URLS},
}


def name_source_dataset_id(source_url: str) -> str | None:
    if not source_url:
        return None
    try:
        return NAME_SOURCE_DATASET_IDS[source_url]
    except KeyError as error:
        raise ValueError(f"Unrecognized Polish display name source URL: {source_url}") from error
