from __future__ import annotations

import json

import pytest

from clew.speakers.base import VoiceprintDB
from clew.speakers.matching import (
    DEFAULT_BORDERLINE_MARGIN,
    STATUS_BORDERLINE,
    STATUS_ENROLLED,
    STATUS_UNKNOWN,
    VoiceIdentity,
    best_voiceprint_match,
    resolve_clusters,
)
from clew.speakers.persisted import (
    SPEAKER_EMBEDDINGS_FILENAME,
    build_payload,
    embeddings_by_label,
    raw_cluster_for,
    read_persisted,
)


def _db(**voices: list[float]) -> VoiceprintDB:
    db = VoiceprintDB()
    for name, embedding in voices.items():
        db.upsert(name, embedding)
    return db


def _unit_at_cosine(cosine: float) -> list[float]:
    return [cosine, (1.0 - cosine * cosine) ** 0.5, 0.0]


class TestBestVoiceprintMatch:
    def test_returns_best_name_and_score_even_below_any_threshold(self):
        db = _db(Alice=[1.0, 0.0, 0.0], Bob=[0.0, 1.0, 0.0])

        name, score = best_voiceprint_match([0.3, 0.9, 0.0], db)

        assert name == "Bob"
        assert score == pytest.approx(0.9487, abs=1e-3)

    def test_no_enrolled_voice_is_none_none(self):
        assert best_voiceprint_match([1.0, 0.0], VoiceprintDB()) == (None, None)

    def test_empty_embedding_is_none_none(self):
        assert best_voiceprint_match([], _db(Alice=[1.0, 0.0])) == (None, None)


class TestResolveClustersBands:
    def test_clear_match_is_enrolled_with_the_name(self):
        identities = resolve_clusters({"SPEAKER_00": _unit_at_cosine(0.95)}, _db(Alice=[1.0, 0.0, 0.0]), {})

        identity = identities["SPEAKER_00"]
        assert identity.status == STATUS_ENROLLED
        assert identity.label == "Alice"
        assert identity.name == "Alice"
        assert identity.score == pytest.approx(0.95)
        assert identity.candidate is None

    def test_borderline_score_never_writes_a_name(self):
        identities = resolve_clusters({"SPEAKER_00": _unit_at_cosine(0.67)}, _db(Alice=[1.0, 0.0, 0.0]), {})

        identity = identities["SPEAKER_00"]
        assert identity.status == STATUS_BORDERLINE
        assert identity.name is None
        assert identity.label == "Voix 1"
        assert identity.candidate == "Alice"
        assert identity.score == pytest.approx(0.67)

    def test_lower_borderline_edge_is_still_borderline(self):
        identities = resolve_clusters({"SPEAKER_00": _unit_at_cosine(0.62)}, _db(Alice=[1.0, 0.0, 0.0]), {})

        assert identities["SPEAKER_00"].status == STATUS_BORDERLINE

    def test_below_the_band_is_unknown_with_no_candidate(self):
        identities = resolve_clusters({"SPEAKER_00": _unit_at_cosine(0.55)}, _db(Alice=[1.0, 0.0, 0.0]), {})

        identity = identities["SPEAKER_00"]
        assert identity.status == STATUS_UNKNOWN
        assert identity.candidate is None
        assert identity.label == "Voix 1"
        assert identity.score == pytest.approx(0.55)

    def test_just_above_the_matched_edge_is_enrolled(self):
        margin = DEFAULT_BORDERLINE_MARGIN
        identities = resolve_clusters({"SPEAKER_00": _unit_at_cosine(0.65 + margin + 0.01)}, _db(A=[1.0, 0.0, 0.0]), {})

        assert identities["SPEAKER_00"].status == STATUS_ENROLLED

    def test_no_enrolled_voice_at_all_is_unknown_with_no_score(self):
        identities = resolve_clusters({"SPEAKER_00": [1.0, 0.0, 0.0]}, VoiceprintDB(), {})

        identity = identities["SPEAKER_00"]
        assert identity.status == STATUS_UNKNOWN
        assert identity.score is None
        assert identity.label == "Voix 1"


class TestResolveClustersLabels:
    def test_unnamed_voices_are_numbered_by_first_speech_time_not_dict_order(self):
        embeddings = {"SPEAKER_00": [1.0, 0.0], "SPEAKER_01": [0.0, 1.0], "SPEAKER_02": [1.0, 1.0]}
        first_speech = {"SPEAKER_00": 30.0, "SPEAKER_01": 5.0, "SPEAKER_02": 12.0}

        identities = resolve_clusters(embeddings, VoiceprintDB(), first_speech)

        assert identities["SPEAKER_01"].label == "Voix 1"
        assert identities["SPEAKER_02"].label == "Voix 2"
        assert identities["SPEAKER_00"].label == "Voix 3"

    def test_enrolled_clusters_do_not_consume_voice_numbers(self):
        embeddings = {"SPEAKER_00": [1.0, 0.0, 0.0], "SPEAKER_01": [0.0, 1.0, 0.0], "SPEAKER_02": [0.0, 0.0, 1.0]}
        first_speech = {"SPEAKER_00": 1.0, "SPEAKER_01": 2.0, "SPEAKER_02": 3.0}

        identities = resolve_clusters(embeddings, _db(Alice=[1.0, 0.0, 0.0]), first_speech)

        assert identities["SPEAKER_00"].label == "Alice"
        assert identities["SPEAKER_01"].label == "Voix 1"
        assert identities["SPEAKER_02"].label == "Voix 2"

    def test_unknown_dash_n_is_never_produced(self):
        embeddings = {f"SPEAKER_0{i}": [float(i), 1.0] for i in range(4)}

        identities = resolve_clusters(embeddings, _db(Alice=[1.0, 0.0]), {})

        assert not any(identity.label.startswith("Unknown") for identity in identities.values())

    def test_clusters_without_a_known_start_follow_those_with_one_then_sort_by_raw_id(self):
        embeddings = {"SPEAKER_03": [1.0], "SPEAKER_01": [1.0], "SPEAKER_02": [1.0]}

        identities = resolve_clusters(embeddings, VoiceprintDB(), {"SPEAKER_02": 9.0})

        assert identities["SPEAKER_02"].label == "Voix 1"
        assert identities["SPEAKER_01"].label == "Voix 2"
        assert identities["SPEAKER_03"].label == "Voix 3"

    def test_a_cluster_known_only_from_the_transcript_is_unknown_and_unscored(self):
        identities = resolve_clusters({}, _db(Alice=[1.0, 0.0]), {"SPEAKER_07": 3.0})

        identity = identities["SPEAKER_07"]
        assert identity.status == STATUS_UNKNOWN
        assert identity.score is None
        assert identity.label == "Voix 1"

    def test_two_clusters_matching_one_voice_share_the_name(self):
        embeddings = {"SPEAKER_00": _unit_at_cosine(0.96), "SPEAKER_01": _unit_at_cosine(0.9)}

        identities = resolve_clusters(embeddings, _db(Alice=[1.0, 0.0, 0.0]), {})

        assert identities["SPEAKER_00"].label == identities["SPEAKER_01"].label == "Alice"

    def test_empty_input_is_empty(self):
        assert resolve_clusters({}, VoiceprintDB(), {}) == {}


class TestPersistedVoices:
    def _identities(self) -> dict[str, VoiceIdentity]:
        return {
            "SPEAKER_00": VoiceIdentity(
                raw="SPEAKER_00", label="Alice", status=STATUS_ENROLLED, name="Alice", score=0.9
            ),
            "SPEAKER_01": VoiceIdentity(
                raw="SPEAKER_01", label="Voix 1", status=STATUS_BORDERLINE, score=0.66, candidate="Bob"
            ),
        }

    def test_payload_round_trips_through_the_file(self, tmp_path):
        embeddings = {"SPEAKER_00": [0.1, 0.2], "SPEAKER_01": [0.3, 0.4]}
        (tmp_path / SPEAKER_EMBEDDINGS_FILENAME).write_text(json.dumps(build_payload(embeddings, self._identities())))

        persisted = read_persisted(tmp_path)

        assert persisted is not None
        assert persisted.clusters == embeddings
        assert persisted.identities["SPEAKER_01"]["label"] == "Voix 1"
        assert persisted.identities["SPEAKER_01"]["status"] == STATUS_BORDERLINE
        assert persisted.identities["SPEAKER_01"]["candidate"] == "Bob"
        assert persisted.identities["SPEAKER_00"]["name"] == "Alice"

    def test_payload_keeps_the_legacy_assignments_for_enrolled_clusters_only(self):
        payload = build_payload({"SPEAKER_00": [0.1], "SPEAKER_01": [0.2]}, self._identities())

        assert payload["version"] == 2
        assert payload["assignments"] == {"SPEAKER_00": "Alice"}

    def test_version_one_files_are_still_read_with_synthesised_identities(self, tmp_path):
        (tmp_path / SPEAKER_EMBEDDINGS_FILENAME).write_text(
            json.dumps(
                {
                    "version": 1,
                    "clusters": {"SPEAKER_00": [0.1, 0.2], "SPEAKER_01": [0.3, 0.4]},
                    "assignments": {"SPEAKER_00": "Alice"},
                }
            )
        )

        persisted = read_persisted(tmp_path)

        assert persisted is not None
        assert persisted.identities["SPEAKER_00"]["label"] == "Alice"
        assert persisted.identities["SPEAKER_00"]["status"] == STATUS_ENROLLED
        assert persisted.identities["SPEAKER_01"]["label"] == "SPEAKER_01"
        assert persisted.identities["SPEAKER_01"]["status"] == STATUS_UNKNOWN

    def test_missing_or_corrupt_file_is_none(self, tmp_path):
        assert read_persisted(tmp_path) is None
        (tmp_path / SPEAKER_EMBEDDINGS_FILENAME).write_text("{not json")
        assert read_persisted(tmp_path) is None

    def test_raw_cluster_for_resolves_a_raw_id_or_the_final_label(self, tmp_path):
        (tmp_path / SPEAKER_EMBEDDINGS_FILENAME).write_text(
            json.dumps(build_payload({"SPEAKER_00": [0.1], "SPEAKER_01": [0.2]}, self._identities()))
        )
        persisted = read_persisted(tmp_path)

        assert raw_cluster_for(persisted, "SPEAKER_01") == "SPEAKER_01"
        assert raw_cluster_for(persisted, "Voix 1") == "SPEAKER_01"
        assert raw_cluster_for(persisted, "Alice") == "SPEAKER_00"
        assert raw_cluster_for(persisted, "Voix 9") is None
        assert raw_cluster_for(None, "Voix 1") is None

    def test_embeddings_by_label_rekeys_the_vectors_to_what_the_transcript_shows(self, tmp_path):
        (tmp_path / SPEAKER_EMBEDDINGS_FILENAME).write_text(
            json.dumps(build_payload({"SPEAKER_00": [0.1], "SPEAKER_01": [0.2]}, self._identities()))
        )

        assert embeddings_by_label(tmp_path) == {"Alice": [0.1], "Voix 1": [0.2]}
        assert embeddings_by_label(tmp_path / "absent") == {}
