import argparse
import copy
import io
import json
import tempfile
import unittest
from contextlib import contextmanager, redirect_stderr
from pathlib import Path
from unittest import mock

from scripts.data_migrations.tidas_schema_202606 import runner as migrate


class TidasSchema202606MigrationTests(unittest.TestCase):
    def test_normalize_version_common_shapes(self):
        self.assertEqual(migrate.normalize_version("1"), "01.00.000")
        self.assertEqual(migrate.normalize_version("1.0"), "01.00.000")
        self.assertEqual(migrate.normalize_version("01.02"), "01.02")
        self.assertEqual(migrate.normalize_version("01.02.003"), "01.02.003")
        self.assertEqual(migrate.normalize_version("v3"), "03.00.000")
        self.assertIsNone(migrate.normalize_version("2025-06"))

    def test_migrates_global_reference_types_and_versions(self):
        doc = {
            "flowDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "1.0"}
                },
                "flowProperties": {
                    "flowProperty": {
                        "referenceToFlowPropertyDataSet": {
                            "@type": "flowproperties data set",
                            "@refObjectId": "00000000-0000-0000-0000-000000000001",
                            "@version": "1",
                        }
                    }
                },
            }
        }

        result = migrate.migrate_document(
            "flows",
            copy.deepcopy(doc),
            type_aliases={"flowproperties data set": "flow property data set"},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version="00.00.001",
        )

        ref = result.document["flowDataSet"]["flowProperties"]["flowProperty"][
            "referenceToFlowPropertyDataSet"
        ]
        self.assertEqual(ref["@type"], "flow property data set")
        self.assertEqual(ref["@version"], "01.00.000")
        self.assertEqual(
            result.document["flowDataSet"]["administrativeInformation"][
                "publicationAndOwnership"
            ]["common:dataSetVersion"],
            "01.00.000",
        )
        self.assertEqual(result.status, "planned")
        self.assertGreaterEqual(len(result.changes), 3)

    def test_ambiguous_reference_type_requires_manual_review(self):
        doc = {
            "unitGroupDataSet": {
                "reference": {
                    "@type": "2322333333333333",
                    "@refObjectId": "00000000-0000-0000-0000-000000000001",
                }
            }
        }

        result = migrate.migrate_document(
            "unitgroups",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        self.assertEqual(result.status, "manual_required")
        self.assertEqual(
            result.document["unitGroupDataSet"]["reference"]["@type"],
            "2322333333333333",
        )
        self.assertTrue(any(issue["rule"] == "A1_reference_type" for issue in result.issues))

    def test_missing_dataset_version_uses_approved_initial_version_when_no_collision(self):
        doc = {
            "flowDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {}
                }
            }
        }

        result = migrate.migrate_document(
            "flows",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={
                "flows": {
                    "00000000-0000-0000-0000-000000000010": {""}
                }
            },
            row_id="00000000-0000-0000-0000-000000000010",
        )

        publication = result.document["flowDataSet"]["administrativeInformation"][
            "publicationAndOwnership"
        ]
        self.assertEqual(publication["common:dataSetVersion"], "01.00.000")
        self.assertEqual(result.status, "planned")
        self.assertFalse(any(issue["rule"] == "A2_dataset_version" for issue in result.issues))

    def test_missing_dataset_version_creates_missing_publication_container(self):
        doc = {"flowPropertyDataSet": {}}

        result = migrate.migrate_document(
            "flowproperties",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={
                "flowproperties": {
                    "00000000-0000-0000-0000-000000000013": {""}
                }
            },
            row_id="00000000-0000-0000-0000-000000000013",
        )

        publication = result.document["flowPropertyDataSet"]["administrativeInformation"][
            "publicationAndOwnership"
        ]
        self.assertEqual(publication["common:dataSetVersion"], "01.00.000")
        self.assertEqual(result.status, "planned")

    def test_dataset_version_parent_container_type_mismatch_stays_manual(self):
        doc = {"flowPropertyDataSet": {"administrativeInformation": "bad"}}

        result = migrate.migrate_document(
            "flowproperties",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={
                "flowproperties": {
                    "00000000-0000-0000-0000-000000000014": {""}
                }
            },
            row_id="00000000-0000-0000-0000-000000000014",
        )

        self.assertEqual(result.status, "manual_required")
        self.assertTrue(any(issue["rule"] == "A2_dataset_version" for issue in result.issues))

    def test_prefixed_root_key_is_normalized_before_dataset_version_backfill(self):
        doc = {"f:flowDataSet": {}}

        result = migrate.migrate_document(
            "flows",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={"flows": {"00000000-0000-0000-0000-000000000015": {""}}},
            row_id="00000000-0000-0000-0000-000000000015",
        )

        self.assertNotIn("f:flowDataSet", result.document)
        self.assertIn("flowDataSet", result.document)
        self.assertEqual(
            result.document["flowDataSet"]["administrativeInformation"][
                "publicationAndOwnership"
            ]["common:dataSetVersion"],
            "01.00.000",
        )
        self.assertEqual(result.status, "planned")
        self.assertTrue(any(change["rule"] == "A9_dataset_root_key" for change in result.changes))

    def test_empty_json_dataset_is_marked_for_delete(self):
        result = migrate.migrate_document(
            "sources",
            {},
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={"sources": {"00000000-0000-0000-0000-000000000016": {""}}},
            row_id="00000000-0000-0000-0000-000000000016",
        )

        self.assertEqual(result.status, "delete_planned")
        self.assertTrue(any(change["rule"] == "D1_empty_json_delete" for change in result.changes))

    def test_missing_dataset_version_remains_manual_when_default_version_collides(self):
        doc = {
            "flowDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {}
                }
            }
        }

        result = migrate.migrate_document(
            "flows",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={
                "flows": {
                    "00000000-0000-0000-0000-000000000010": {"", "01.00.000"}
                }
            },
            row_id="00000000-0000-0000-0000-000000000010",
        )

        self.assertEqual(result.status, "manual_required")
        self.assertTrue(any(issue["rule"] == "A2_dataset_version" for issue in result.issues))

    def test_empty_dataset_version_uses_approved_initial_version_when_no_collision(self):
        doc = {
            "processDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": ""}
                }
            }
        }

        result = migrate.migrate_document(
            "processes",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="",
            version_index={
                "processes": {
                    "00000000-0000-0000-0000-000000000011": {""}
                }
            },
            row_id="00000000-0000-0000-0000-000000000011",
        )

        self.assertEqual(
            result.document["processDataSet"]["administrativeInformation"][
                "publicationAndOwnership"
            ]["common:dataSetVersion"],
            "01.00.000",
        )
        self.assertEqual(result.status, "planned")

    def test_comma_dataset_version_is_normalized_when_no_collision(self):
        doc = {
            "processDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "01,01.000"}
                }
            }
        }

        result = migrate.migrate_document(
            "processes",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            current_version="01,01.000",
            version_index={
                "processes": {
                    "00000000-0000-0000-0000-000000000012": {"01,01.000"}
                }
            },
            row_id="00000000-0000-0000-0000-000000000012",
        )

        self.assertEqual(
            result.document["processDataSet"]["administrativeInformation"][
                "publicationAndOwnership"
            ]["common:dataSetVersion"],
            "01.01.000",
        )
        self.assertEqual(result.status, "planned")

    def test_reference_type_is_repaired_from_approved_path_mapping_not_value_alias(self):
        doc = {
            "processDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "01.00.000"}
                },
                "modellingAndValidation": {
                    "complianceDeclarations": {
                        "compliance": {
                            "common:referenceToComplianceSystem": {
                                "@type": "Compliance system",
                                "@refObjectId": "00000000-0000-0000-0000-000000000020",
                                "@version": "01.00.000",
                            }
                        }
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "processes",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        ref = result.document["processDataSet"]["modellingAndValidation"][
            "complianceDeclarations"
        ]["compliance"]["common:referenceToComplianceSystem"]
        self.assertEqual(ref["@type"], "source data set")
        self.assertEqual(result.status, "planned")
        self.assertFalse(any(issue["rule"] == "A1_reference_type" for issue in result.issues))

    def test_untrusted_reference_type_value_stays_manual_on_unknown_path(self):
        doc = {
            "processDataSet": {
                "someUnknownReference": {
                    "@type": "Compliance system",
                    "@refObjectId": "00000000-0000-0000-0000-000000000020",
                    "@version": "01.00.000",
                }
            }
        }

        result = migrate.migrate_document(
            "processes",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        self.assertEqual(result.status, "manual_required")
        self.assertEqual(
            result.document["processDataSet"]["someUnknownReference"]["@type"],
            "Compliance system",
        )
        self.assertTrue(any(issue["rule"] == "A1_reference_type" for issue in result.issues))

    def test_invalid_reference_version_is_filled_from_unique_target_dataset_version(self):
        doc = {
            "lifeCycleModelDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "01.00.000"}
                },
                "lifeCycleModelInformation": {
                    "technology": {
                        "processes": {
                            "processInstance": {
                                "referenceToProcess": {
                                    "@type": "process data set",
                                    "@refObjectId": "00000000-0000-0000-0000-000000000030",
                                    "@version": "         ",
                                }
                            }
                        }
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "lifecyclemodels",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            version_index={
                "processes": {
                    "00000000-0000-0000-0000-000000000030": {"01.02.003"}
                }
            },
        )

        ref = result.document["lifeCycleModelDataSet"]["lifeCycleModelInformation"][
            "technology"
        ]["processes"]["processInstance"]["referenceToProcess"]
        self.assertEqual(ref["@version"], "01.02.003")
        self.assertEqual(result.status, "planned")
        self.assertFalse(any(issue["rule"] == "A2_reference_version" for issue in result.issues))

    def test_invalid_reference_version_uses_highest_canonical_version_when_target_has_multiple_versions(self):
        doc = {
            "lifeCycleModelDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "01.00.000"}
                },
                "lifeCycleModelInformation": {
                    "technology": {
                        "processes": {
                            "processInstance": {
                                "referenceToProcess": {
                                    "@type": "process data set",
                                    "@refObjectId": "00000000-0000-0000-0000-000000000030",
                                    "@version": "",
                                }
                            }
                        }
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "lifecyclemodels",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            version_index={
                "processes": {
                    "00000000-0000-0000-0000-000000000030": {"01.00.000", "01.02.003"}
                }
            },
        )

        ref = result.document["lifeCycleModelDataSet"]["lifeCycleModelInformation"][
            "technology"
        ]["processes"]["processInstance"]["referenceToProcess"]
        self.assertEqual(ref["@version"], "01.02.003")
        self.assertEqual(result.status, "planned")
        self.assertFalse(any(issue["rule"] == "A2_reference_version" for issue in result.issues))

    def test_invalid_reference_version_stays_manual_when_target_has_no_canonical_version(self):
        doc = {
            "lifeCycleModelDataSet": {
                "administrativeInformation": {
                    "publicationAndOwnership": {"common:dataSetVersion": "01.00.000"}
                },
                "lifeCycleModelInformation": {
                    "technology": {
                        "processes": {
                            "processInstance": {
                                "referenceToProcess": {
                                    "@type": "process data set",
                                    "@refObjectId": "00000000-0000-0000-0000-000000000030",
                                    "@version": "",
                                }
                            }
                        }
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "lifecyclemodels",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
            version_index={
                "processes": {
                    "00000000-0000-0000-0000-000000000030": {"invalid-version"}
                }
            },
        )

        ref = result.document["lifeCycleModelDataSet"]["lifeCycleModelInformation"][
            "technology"
        ]["processes"]["processInstance"]["referenceToProcess"]
        self.assertEqual(ref["@version"], "")
        self.assertEqual(result.status, "manual_required")
        self.assertTrue(any(issue["rule"] == "A2_reference_version" for issue in result.issues))

    def test_reference_type_is_repaired_from_dataset_reference_field_name(self):
        doc = {
            "flowDataSet": {
                "flowProperties": {
                    "flowProperty": {
                        "referenceToFlowPropertyDataSet": {
                            "@type": "asdaaaaaaaaaaaaaaa",
                            "@refObjectId": "00000000-0000-0000-0000-000000000050",
                            "@version": "01.00.000",
                        }
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "flows",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        ref = result.document["flowDataSet"]["flowProperties"]["flowProperty"][
            "referenceToFlowPropertyDataSet"
        ]
        self.assertEqual(ref["@type"], "flow property data set")
        self.assertFalse(any(issue["rule"] == "A1_reference_type" for issue in result.issues))

    def test_version_lookup_collection_ignores_invalid_reference_uuid(self):
        rows = [
            {
                "id": "00000000-0000-0000-0000-000000000040",
                "json": {
                    "flowDataSet": {
                        "administrativeInformation": {
                            "dataEntryBy": {
                                "common:referenceToDataSetFormat": {
                                    "@type": "source data set",
                                    "@refObjectId": "",
                                    "@version": "",
                                }
                            }
                        }
                    }
                },
            }
        ]

        lookup_ids = migrate.collect_version_lookup_ids(
            table="flows",
            rows=rows,
            type_aliases={},
        )

        self.assertEqual(
            lookup_ids,
            {"flows": {"00000000-0000-0000-0000-000000000040"}},
        )

    def test_lcia_boolean_and_uncertainty_key_migration(self):
        doc = {
            "LCIAMethodDataSet": {
                "modellingAndValidation": {
                    "LCIAMethod": {
                        "normalisationAndWeighting": {
                            "normalisation": "true",
                            "weighting": "false",
                        },
                        "characterisationFactors": {
                            "factor": [
                                {"uncertaintyType": "normal"},
                            ]
                        },
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "lciamethods",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        naw = result.document["LCIAMethodDataSet"]["modellingAndValidation"][
            "LCIAMethod"
        ]["normalisationAndWeighting"]
        factor = result.document["LCIAMethodDataSet"]["modellingAndValidation"][
            "LCIAMethod"
        ]["characterisationFactors"]["factor"][0]
        self.assertIs(naw["normalisation"], True)
        self.assertIs(naw["weighting"], False)
        self.assertNotIn("uncertaintyType", factor)
        self.assertEqual(factor["uncertaintyDistributionType"], "normal")

    def test_process_location_codes_are_rewritten_on_location_fields_only(self):
        doc = {
            "processDataSet": {
                "processInformation": {
                    "geography": {
                        "locationOfOperationSupplyOrProduction": {
                            "@location": "CN-HK",
                            "#text": "CN-HK should remain in prose",
                        },
                        "subLocationOfOperationSupplyOrProduction": {
                            "@location": "CN-TW"
                        },
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "processes",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        geography = result.document["processDataSet"]["processInformation"]["geography"]
        self.assertEqual(
            geography["locationOfOperationSupplyOrProduction"]["@location"], "HK"
        )
        self.assertEqual(
            geography["subLocationOfOperationSupplyOrProduction"]["@location"], "TW"
        )
        self.assertEqual(
            geography["locationOfOperationSupplyOrProduction"]["#text"],
            "CN-HK should remain in prose",
        )

    def test_lifecycle_model_integer_and_missing_versions(self):
        doc = {
            "lifeCycleModelDataSet": {
                "lifeCycleModelInformation": {
                    "quantitativeReference": {
                        "referenceToReferenceProcess": "12"
                    },
                    "technology": {
                        "processes": {
                            "processInstance": {
                                "connections": {
                                    "outputExchange": {
                                        "@flowUUID": "00000000-0000-0000-0000-000000000001",
                                        "downstreamProcess": {
                                            "@id": "1",
                                            "@flowUUID": "00000000-0000-0000-0000-000000000002",
                                        },
                                    }
                                }
                            }
                        }
                    },
                }
            }
        }

        result = migrate.migrate_document(
            "lifecyclemodels",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version="00.00.001",
        )

        root = result.document["lifeCycleModelDataSet"]["lifeCycleModelInformation"]
        self.assertEqual(root["quantitativeReference"]["referenceToReferenceProcess"], 12)
        output = root["technology"]["processes"]["processInstance"]["connections"][
            "outputExchange"
        ]
        self.assertEqual(output["@version"], "00.00.001")
        self.assertEqual(output["downstreamProcess"]["@version"], "00.00.001")

    def test_lifecycle_model_leading_zero_reference_process_is_manual(self):
        doc = {
            "lifeCycleModelDataSet": {
                "lifeCycleModelInformation": {
                    "quantitativeReference": {
                        "referenceToReferenceProcess": "007"
                    }
                }
            }
        }

        result = migrate.migrate_document(
            "lifecyclemodels",
            copy.deepcopy(doc),
            type_aliases={},
            lcia_review_map=migrate.LciaReviewMap(scope={}, method={}),
            unresolved_lifecycle_version=None,
        )

        self.assertEqual(result.status, "manual_required")
        self.assertEqual(
            result.document["lifeCycleModelDataSet"]["lifeCycleModelInformation"][
                "quantitativeReference"
            ]["referenceToReferenceProcess"],
            "007",
        )


class _FakeCursor:
    def __init__(self, conn: "_FakePsycopgConnection") -> None:
        self._conn = conn
        self._rows: list[dict] = []

    def __enter__(self) -> "_FakeCursor":
        return self

    def __exit__(self, exc_type, exc, tb) -> bool:
        return False

    def execute(self, sql: str, params=None) -> None:
        self._conn._on_execute(sql, params, self)

    def fetchall(self) -> list[dict]:
        return list(self._rows)


class _FakePsycopgConnection:
    """Faithful model of psycopg 3 autocommit / implicit-tx / savepoint semantics."""

    def __init__(
        self,
        *,
        table_rows: dict[str, list[dict]],
        conflict_ids: set[str] | None = None,
        fail_commit_on_tx: set[int] | None = None,
    ) -> None:
        self.autocommit = False
        self.in_transaction = False
        self.savepoint_depth = 0
        self.top_level_tx_count = 0
        self.savepoint_tx_count = 0
        self.rollback_calls = 0
        self.committed_ops: list[tuple[str, str, str]] = []
        self._pending_ops: list[tuple[str, str, str]] = []
        self._savepoint_snapshots: list[int] = []
        self._table_rows = {k: list(v) for k, v in table_rows.items()}
        self._conflict_ids = set(conflict_ids or ())
        self._fail_commit_on_tx = set(fail_commit_on_tx or ())
        self._tx_index = 0

    def __enter__(self) -> "_FakePsycopgConnection":
        return self

    def __exit__(self, exc_type, exc, tb) -> bool:
        if self.in_transaction:
            if exc_type is None:
                self.committed_ops.extend(self._pending_ops)
            self._pending_ops.clear()
            self._savepoint_snapshots.clear()
            self.savepoint_depth = 0
            self.in_transaction = False
        return False

    def cursor(self) -> _FakeCursor:
        return _FakeCursor(self)

    def commit(self) -> None:
        if self.in_transaction:
            self.committed_ops.extend(self._pending_ops)
            self._pending_ops.clear()
            self._savepoint_snapshots.clear()
            self.savepoint_depth = 0
            self.in_transaction = False

    def rollback(self) -> None:
        self.rollback_calls += 1
        self._pending_ops.clear()
        self._savepoint_snapshots.clear()
        self.savepoint_depth = 0
        self.in_transaction = False

    @contextmanager
    def transaction(self):
        nested = self.in_transaction
        if nested:
            self.savepoint_tx_count += 1
            self.savepoint_depth += 1
            self._savepoint_snapshots.append(len(self._pending_ops))
        else:
            self.top_level_tx_count += 1
            self._tx_index += 1
            self.in_transaction = True
        tx_num = self._tx_index
        try:
            yield
        except BaseException:
            if nested:
                snap = self._savepoint_snapshots.pop()
                del self._pending_ops[snap:]
                self.savepoint_depth -= 1
            else:
                self._pending_ops.clear()
                self.in_transaction = False
            raise
        else:
            if nested:
                self._savepoint_snapshots.pop()
                self.savepoint_depth -= 1
            else:
                if tx_num in self._fail_commit_on_tx:
                    self._pending_ops.clear()
                    self.in_transaction = False
                    raise RuntimeError(f"simulated commit failure on tx {tx_num}")
                self.committed_ops.extend(self._pending_ops)
                self._pending_ops.clear()
                self.in_transaction = False

    def _on_execute(self, sql: str, params, cur: _FakeCursor) -> None:
        if not self.autocommit and not self.in_transaction:
            self.in_transaction = True

        normalized = " ".join(sql.strip().lower().split())
        if normalized.startswith("set "):
            cur._rows = []
            return

        if normalized.startswith("select id::text as id, trim(version::text) as version, t.xmin::text"):
            table = normalized.split("from public.", 1)[1].split(" ", 1)[0]
            rows = self._table_rows.get(table, [])
            if "and (t.id, t.version) >" in normalized:
                after_id, after_version, limit = params
                filtered = [
                    r for r in rows if (r["id"], r["version"]) > (after_id, after_version)
                ][:limit]
            else:
                (limit,) = params
                filtered = rows[:limit]
            cur._rows = filtered
            return

        if normalized.startswith("select id::text as id, trim(version::text) as version from public."):
            table = normalized.split("from public.", 1)[1].split(" ", 1)[0]
            (ids,) = params
            id_set = set(ids)
            cur._rows = [
                {"id": r["id"], "version": r["version"]}
                for r in self._table_rows.get(table, [])
                if r["id"] in id_set
            ]
            return

        if normalized.startswith("delete from public."):
            table = normalized.split("delete from public.", 1)[1].split(" ", 1)[0]
            row_id, row_version, _xmin = params
            if row_id in self._conflict_ids:
                cur._rows = []
                return
            op = ("delete", table, row_id)
            if self.in_transaction:
                self._pending_ops.append(op)
            else:
                self.committed_ops.append(op)
            cur._rows = [{"deleted_id": row_id}]
            return

        if normalized.startswith("update public."):
            table = normalized.split("update public.", 1)[1].split(" ", 1)[0]
            if len(params) == 6:
                _payload1, _payload2, new_version, row_id, _row_version, _xmin = params
            else:
                _payload, row_id, row_version, _xmin = params
                new_version = "01.00.000"
            if row_id in self._conflict_ids:
                cur._rows = []
                return
            op = ("update", table, row_id)
            if self.in_transaction:
                self._pending_ops.append(op)
            else:
                self.committed_ops.append(op)
            cur._rows = [{"new_version": new_version}]
            return

        raise AssertionError(f"Unexpected SQL in fake connection: {sql}")


class TidasSchema202606ApplyTransactionTests(unittest.TestCase):
    @staticmethod
    def _make_planned_flow_row(row_id: str) -> dict:
        return {
            "id": row_id,
            "version": "1.0",
            "row_xmin": "101",
            "json": {
                "flowDataSet": {
                    "administrativeInformation": {
                        "publicationAndOwnership": {"common:dataSetVersion": "1.0"}
                    }
                }
            },
        }

    @staticmethod
    def _make_empty_delete_row(row_id: str) -> dict:
        return {
            "id": row_id,
            "version": "",
            "row_xmin": "202",
            "json": {},
        }

    @staticmethod
    def _make_args(
        *,
        out_path: Path,
        tables: str = "flows",
        batch_size: int = 2,
        dry_run: bool = False,
        continue_on_error: bool = False,
    ) -> argparse.Namespace:
        return argparse.Namespace(
            environment="dev",
            database_url="postgresql://unit-test",
            type_map=None,
            lcia_review_map=None,
            out=str(out_path),
            tables=tables,
            page_size=100,
            all_rows=True,
            unresolved_lifecycle_version=None,
            run_id="test-run-1040",
            event_hashes=False,
            compact_events=True,
            emit_clean=False,
            batch_size=batch_size,
            dry_run=dry_run,
            suppress_user_triggers=True,
            continue_on_error=continue_on_error,
            progress_every_pages=0,
        )

    def _run_apply(self, fake_conn: _FakePsycopgConnection, **kwargs):
        with tempfile.TemporaryDirectory() as tmpdir:
            out_path = Path(tmpdir) / "audit.jsonl"
            args = self._make_args(out_path=out_path, **kwargs)
            stderr_buf = io.StringIO()
            with mock.patch.object(migrate, "connect", return_value=fake_conn):
                with redirect_stderr(stderr_buf):
                    rc = migrate.cmd_apply(args)
            events = [
                json.loads(line)
                for line in out_path.read_text(encoding="utf-8").splitlines()
                if line.strip()
            ]
            summary_lines = [
                json.loads(line)
                for line in stderr_buf.getvalue().splitlines()
                if line.strip()
            ]
            return rc, events, summary_lines[-1]["counts"]

    def test_batches_commit_as_top_level_transactions_and_survive_later_conflict(self):
        r1 = "00000000-0000-4000-8000-000000000001"
        r2 = "00000000-0000-4000-8000-000000000002"
        r3 = "00000000-0000-4000-8000-000000000003"
        r4 = "00000000-0000-4000-8000-000000000004"
        fake = _FakePsycopgConnection(
            table_rows={
                "flows": [
                    self._make_planned_flow_row(r1),
                    self._make_planned_flow_row(r2),
                    self._make_planned_flow_row(r3),
                    self._make_planned_flow_row(r4),
                ]
            },
            conflict_ids={r4},
        )

        rc, events, counts = self._run_apply(
            fake, batch_size=2, continue_on_error=True
        )

        self.assertEqual(rc, 0)
        self.assertEqual(fake.savepoint_tx_count, 0)
        self.assertEqual(fake.top_level_tx_count, 2)
        self.assertEqual(fake.rollback_calls, 0)
        self.assertEqual(fake.committed_ops, [("update", "flows", r1), ("update", "flows", r2)])
        self.assertEqual(counts, {"written": 2, "write_conflict": 2})
        self.assertEqual(
            [(e["id"], e["status"]) for e in events],
            [
                (r1, "written"),
                (r2, "written"),
                (r3, "write_conflict"),
                (r4, "write_conflict"),
            ],
        )

    def test_abort_on_batch_error_preserves_prior_committed_batches_and_omits_uncommitted_written_logs(self):
        r1 = "00000000-0000-4000-8000-000000000011"
        r2 = "00000000-0000-4000-8000-000000000012"
        r3 = "00000000-0000-4000-8000-000000000013"
        fake = _FakePsycopgConnection(
            table_rows={
                "flows": [self._make_planned_flow_row(r1)],
                "sources": [
                    self._make_empty_delete_row(r2),
                    self._make_empty_delete_row(r3),
                ],
            },
            conflict_ids={r3},
        )

        rc, events, counts = self._run_apply(
            fake, tables="flows,sources", batch_size=2, continue_on_error=False
        )

        self.assertEqual(rc, 1)
        self.assertEqual(fake.savepoint_tx_count, 0)
        self.assertEqual(fake.committed_ops, [("update", "flows", r1)])
        self.assertEqual(counts, {"written": 1, "write_conflict": 2})
        self.assertEqual(
            [(e["id"], e["status"]) for e in events],
            [
                (r1, "written"),
                (r2, "write_conflict"),
                (r3, "write_conflict"),
            ],
        )

    def test_commit_failure_does_not_emit_written_audit_events(self):
        r1 = "00000000-0000-4000-8000-000000000021"
        r2 = "00000000-0000-4000-8000-000000000022"
        fake = _FakePsycopgConnection(
            table_rows={
                "flows": [
                    self._make_planned_flow_row(r1),
                    self._make_planned_flow_row(r2),
                ]
            },
            fail_commit_on_tx={1},
        )

        rc, events, counts = self._run_apply(
            fake, batch_size=2, continue_on_error=False
        )

        self.assertEqual(rc, 1)
        self.assertEqual(fake.committed_ops, [])
        self.assertEqual(counts, {"write_conflict": 2})
        self.assertEqual(
            [(e["id"], e["status"]) for e in events],
            [(r1, "write_conflict"), (r2, "write_conflict")],
        )

    def test_dry_run_rolls_back_top_level_batches_and_records_rolled_back(self):
        r1 = "00000000-0000-4000-8000-000000000031"
        r2 = "00000000-0000-4000-8000-000000000032"
        fake = _FakePsycopgConnection(
            table_rows={
                "flows": [
                    self._make_planned_flow_row(r1),
                    self._make_empty_delete_row(r2),
                ]
            },
        )

        rc, events, counts = self._run_apply(
            fake, batch_size=1, dry_run=True
        )

        self.assertEqual(rc, 0)
        self.assertEqual(fake.savepoint_tx_count, 0)
        self.assertEqual(fake.top_level_tx_count, 2)
        self.assertEqual(fake.committed_ops, [])
        self.assertEqual(counts, {"rolled_back": 2})
        self.assertEqual(
            [(e["id"], e["status"]) for e in events],
            [(r1, "rolled_back"), (r2, "rolled_back")],
        )

    def test_manual_required_and_clean_rows_do_not_open_write_transactions(self):
        r_clean = "00000000-0000-4000-8000-000000000041"
        r_manual = "00000000-0000-4000-8000-000000000042"
        r_planned = "00000000-0000-4000-8000-000000000043"
        fake = _FakePsycopgConnection(
            table_rows={
                "flows": [
                    {
                        "id": r_clean,
                        "version": "01.00.000",
                        "row_xmin": "301",
                        "json": {
                            "flowDataSet": {
                                "administrativeInformation": {
                                    "publicationAndOwnership": {
                                        "common:dataSetVersion": "01.00.000"
                                    }
                                }
                            }
                        },
                    },
                    {
                        "id": r_manual,
                        "version": "2025-06",
                        "row_xmin": "302",
                        "json": {
                            "flowDataSet": {
                                "administrativeInformation": {
                                    "publicationAndOwnership": {
                                        "common:dataSetVersion": "2025-06"
                                    }
                                }
                            }
                        },
                    },
                    self._make_planned_flow_row(r_planned),
                ]
            },
        )

        rc, events, counts = self._run_apply(fake, batch_size=2)

        self.assertEqual(rc, 0)
        self.assertEqual(fake.savepoint_tx_count, 0)
        self.assertEqual(fake.top_level_tx_count, 1)
        self.assertEqual(fake.committed_ops, [("update", "flows", r_planned)])
        self.assertEqual(counts, {"clean": 1, "manual_required": 1, "written": 1})
        self.assertEqual(
            [(e["id"], e["status"]) for e in events],
            [(r_manual, "manual_required"), (r_planned, "written")],
        )


if __name__ == "__main__":
    unittest.main()
