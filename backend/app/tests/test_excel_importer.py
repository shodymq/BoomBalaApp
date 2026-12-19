import json
from pathlib import Path
import tempfile
import unittest

from openpyxl import Workbook

from scripts.prepare_birthday_excel_import import load_rows, reconcile, write_report


class BirthdayExcelImporterTests(unittest.TestCase):
    def test_dry_run_detects_duplicate_overlap_and_unknown_payment_without_pii(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            workbook = Workbook()
            sheet = workbook.active
            sheet.append([
                'import_row_id', 'branch', 'room', 'date', 'start_time', 'end_time',
                'customer_name', 'phone', 'payment_amount', 'payment_method',
            ])
            sheet.append(['a', 'Main', 'Blue', '2099-05-15', '10:00', '14:00', 'Private Parent', '+77070000001', 20000, 'cash'])
            sheet.append(['b', 'Main', 'Blue', '2099-05-15', '13:00', '17:00', 'Another Parent', '+77070000002', 20000, 'cash'])
            sheet.append(['a', 'Main', 'Blue', '2099-05-15', '10:00', '14:00', 'Private Parent', '+77070000001', 20000, 'card'])
            sheet.append(['c', 'Unknown', 'Blue', '2099-05-15', '10:00', '14:00', 'Third Parent', '+77070000003', None, 'online'])
            sheet.append([None, 'Main', 'Blue', '2099-05-16', '10:00', '14:00', 'Fourth Parent', '+77070000004', 20000, 'cash'])
            sheet.append(['a', 'Main', 'Blue', '2099-05-17', '10:00', '14:00', 'Fifth Parent', '+77070000005', 20000, 'cash'])
            input_path = root / 'synthetic.xlsx'
            workbook.save(input_path)

            rows = load_rows(input_path)
            findings = reconcile(
                rows,
                branch_map={'main': 'real-branch-id'},
                room_map={'main|blue': 'real-room-id'},
                required_hours=4,
                buffer_minutes=0,
            )
            report_path = root / 'report.json'
            write_report(report_path, input_path, findings)
            report = json.loads(report_path.read_text(encoding='utf-8'))

            reasons = {reason for finding in findings for reason in finding.reasons}
            self.assertIn('overlap', reasons)
            self.assertIn('duplicate_row', reasons)
            self.assertIn('unknown_branch_mapping', reasons)
            self.assertIn('payment_amount_unknown', reasons)
            missing_id = next(finding for finding in findings if finding.row_number == 6)
            self.assertIn('import_row_id_missing', missing_id.reasons)
            duplicate_id = next(finding for finding in findings if finding.row_number == 7)
            self.assertIn('duplicate_import_row_id', duplicate_id.reasons)
            self.assertEqual(report['writes_performed'], False)
            report_text = report_path.read_text(encoding='utf-8')
            self.assertNotIn('Private Parent', report_text)
            self.assertNotIn('+77070000001', report_text)
            self.assertNotIn('20000', report_text)
