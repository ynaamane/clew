from __future__ import annotations

from unittest import mock

import pytest

from clew.config import Config
from clew.pipeline import _rename_output_dir, _slugify, run_reprocess, run_summarize


class TestAccentedTitlesKeepTheirLetters:
    @pytest.mark.parametrize(
        ("title", "slug"),
        [
            ("Évaluation à mi-parcours", "evaluation-a-mi-parcours"),
            ("Réunion équipe — point d'avancement été", "reunion-equipe-point-davancement-ete"),
            ("Bilan de l'année écoulée", "bilan-de-lannee-ecoulee"),
            ("Çà et là", "ca-et-la"),
            ("Naïve Über Façade", "naive-uber-facade"),
            ("Cœur et æther", "coeur-et-aether"),
            ("Straße", "strasse"),
        ],
    )
    def test_the_base_letter_survives_the_accent(self, title, slug):
        assert _slugify(title) == slug

    def test_text_with_no_ascii_equivalent_still_yields_nothing_rather_than_noise(self):
        assert _slugify("会议记录") == ""

    def test_an_accent_never_leaves_a_stray_combining_mark(self):
        assert _slugify("équipe") == "equipe"

    def test_the_underscore_guarantee_the_rename_relies_on_still_holds(self):
        assert "_" not in _slugify("Équipe_projet été")


class TestRenamingNeverStacksSlugs:
    def _meeting(self, tmp_path, name):
        directory = tmp_path / name
        directory.mkdir()
        (directory / "transcript.md").write_text("hello")
        return directory

    def test_a_folder_that_already_has_a_slug_gets_the_new_one_instead_of_both(self, tmp_path):
        source = self._meeting(tmp_path, "2026-11-26_1203_budget-review")

        result = _rename_output_dir(source, "sprint-planning")

        assert result == tmp_path / "2026-11-26_1203_sprint-planning"
        assert result.is_dir()
        assert not source.exists()

    def test_the_same_slug_again_leaves_the_folder_exactly_where_it_is(self, tmp_path):
        source = self._meeting(tmp_path, "2026-11-26_1203_budget-review")

        result = _rename_output_dir(source, "budget-review")

        assert result == source
        assert source.is_dir()
        assert not (tmp_path / "2026-11-26_1203_budget-review-2").exists()

    def test_a_folder_that_took_a_collision_suffix_keeps_it_when_retitled_identically(self, tmp_path):
        self._meeting(tmp_path, "2026-11-26_1203_budget-review")
        source = self._meeting(tmp_path, "2026-11-26_1203_budget-review-2")

        result = _rename_output_dir(source, "budget-review")

        assert result == source
        assert not (tmp_path / "2026-11-26_1203_budget-review-3").exists()

    def test_a_retitle_that_collides_with_another_meeting_still_gets_a_suffix(self, tmp_path):
        self._meeting(tmp_path, "2026-11-26_1203_sprint-planning")
        source = self._meeting(tmp_path, "2026-11-26_1203_budget-review")

        result = _rename_output_dir(source, "sprint-planning")

        assert result == tmp_path / "2026-11-26_1203_sprint-planning-2"

    def test_the_swift_collision_marker_is_still_replaced_not_kept(self, tmp_path):
        source = self._meeting(tmp_path, "2026-01-01_1200_2")

        assert _rename_output_dir(source, "budget-review") == tmp_path / "2026-01-01_1200_budget-review"

    def test_a_folder_that_is_not_a_dated_meeting_just_gets_the_slug_appended(self, tmp_path):
        source = self._meeting(tmp_path, "scratch")

        assert _rename_output_dir(source, "budget-review") == tmp_path / "scratch_budget-review"

    def test_a_slug_containing_a_date_like_word_is_still_one_slug(self, tmp_path):
        source = self._meeting(tmp_path, "2026-11-26_1203_q3-2026-1200-review")

        result = _rename_output_dir(source, "plan")

        assert result == tmp_path / "2026-11-26_1203_plan"


def _summarizer(title):
    summarizer = mock.MagicMock()
    summarizer.is_available.return_value = True
    summarizer.summarize.return_value = "## Summary\nthe budget was discussed.\n"
    summarizer.generate_title.return_value = title
    return summarizer


class TestTheRealPathsDoNotStackEither:
    def test_summarizing_an_already_titled_meeting_replaces_the_title(self, tmp_path):
        meeting = tmp_path / "2026-11-26_1203_budget-review"
        meeting.mkdir()
        (meeting / "transcript.md").write_text("# Transcript\nthe budget was discussed.")
        config = Config()
        config.output.dir = str(tmp_path)

        with (
            mock.patch("clew.pipeline.create_summarizer", return_value=_summarizer("sprint planning")),
            mock.patch("clew.summarization.llama_cpp_summarizer._ensure_model"),
        ):
            run_summarize(config, str(meeting / "transcript.md"))

        assert sorted(p.name for p in tmp_path.iterdir()) == ["2026-11-26_1203_sprint-planning"]

    def test_retranscribing_a_titled_meeting_does_not_add_a_second_slug(self, tmp_path):
        meeting = tmp_path / "2026-11-25_1000_budget-review"
        meeting.mkdir()
        (meeting / "recording.wav").write_bytes(b"audio")
        (meeting / "transcript.md").write_text("# Transcript\nold")
        config = Config()
        config.output.dir = str(tmp_path)

        def engine(config, audio, out_dir):
            renamed = _rename_output_dir(out_dir, "sprint-planning")
            (renamed / "transcript.md").write_text("# Transcript\nnew")
            return renamed

        with mock.patch("clew.pipeline._do_transcribe_and_summarize", side_effect=engine):
            run_reprocess(config, str(meeting))

        assert sorted(p.name for p in tmp_path.iterdir()) == ["2026-11-25_1000_sprint-planning"]
