BEGIN;
-- BCP V2 candidate. Review + run only on verified maintenance window. Never expose private map.
-- Existing closed/completed history is preserved; refuse any active room.
DO $guard$ BEGIN
 IF EXISTS (SELECT 1 FROM public.bcp_web_rooms WHERE status IN ('lobby','playing')) THEN
  RAISE EXCEPTION 'BCP_V2_ACTIVE_ROOMS_BLOCK_MIGRATION';
 END IF;
 IF (SELECT count(*) FROM bcp_private.action_master) <> 287 THEN
  RAISE EXCEPTION 'BCP_V2_ACTION_MASTER_DRIFT';
 END IF;
END $guard$;
ALTER TABLE public.bcp_web_members DROP CONSTRAINT bcp_web_members_role_key_check;
ALTER TABLE public.bcp_web_members ADD CONSTRAINT bcp_web_members_role_key_check CHECK (role_key IS NULL OR role_key IN ('CMC','CMD_HO','CMD_PPD','CMD_NKL','CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL'));
ALTER TABLE public.bcp_web_members DROP CONSTRAINT bcp_web_members_pending_role_valid;
ALTER TABLE public.bcp_web_members ADD CONSTRAINT bcp_web_members_pending_role_valid CHECK (pending_role_key IS NULL OR pending_role_key IN ('CMC','CMD_HO','CMD_PPD','CMD_NKL','CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL'));
CREATE TABLE bcp_private.web_basic_plan_records_v2 (
 room_id uuid NOT NULL REFERENCES public.bcp_web_rooms(id) ON DELETE CASCADE,
 round_no smallint NOT NULL CHECK (round_no BETWEEN 1 AND 4),
 role_key text NOT NULL CHECK (role_key IN ('CMD','CMC','CMT_HO','CMT_PPD','CMT_NKL')),
 member_id uuid NOT NULL REFERENCES public.bcp_web_members(id) ON DELETE CASCADE,
 crisis_level smallint CHECK (crisis_level BETWEEN 1 AND 3),
 situation text NOT NULL CHECK (char_length(situation) BETWEEN 1 AND 1200),
 proposed_response text NOT NULL CHECK (char_length(proposed_response) BETWEEN 1 AND 1200),
 rationale text NOT NULL CHECK (char_length(rationale) BETWEEN 1 AND 1200),
 twist_reviewed boolean NOT NULL,
 submitted_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(room_id,round_no,role_key)
);
REVOKE ALL ON bcp_private.web_basic_plan_records_v2 FROM PUBLIC,anon,authenticated;

CREATE TABLE bcp_private.web_macro_map_v2 (
 card_key text PRIMARY KEY REFERENCES bcp_private.action_master(card_key),
 macro_id text NOT NULL, macro_title text NOT NULL, site_type text NOT NULL,
 chp_code text NOT NULL, owner_label text NOT NULL
);
REVOKE ALL ON bcp_private.web_macro_map_v2 FROM PUBLIC, anon, authenticated;
INSERT INTO bcp_private.web_macro_map_v2 (card_key,macro_id,macro_title,site_type,chp_code,owner_label) VALUES
('Factory:CHP-1:5','M-F-001','ประสานงานและสั่งการ · สั่งลดงานที่ใช้แรงกลางแจ้ง','Factory','CHP-1','CMD'),
('Factory:CHP-1:7','M-F-001','ประสานงานและสั่งการ · สั่งลดงานที่ใช้แรงกลางแจ้ง','Factory','CHP-1','CMD'),
('Factory:CHP-1:1','M-F-002','ประเมินและแจ้งเหตุ · ประเมินระดับมลพิษและพื้นที่ที่ได้','Factory','CHP-1','CMT'),
('Factory:CHP-1:9','M-F-002','ประเมินและแจ้งเหตุ · ประเมินระดับมลพิษและพื้นที่ที่ได้','Factory','CHP-1','CMT'),
('Factory:CHP-1:2','M-F-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','Factory','CHP-1','CMT'),
('Factory:CHP-1:3','M-F-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','Factory','CHP-1','CMT'),
('Factory:CHP-1:4','M-F-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','Factory','CHP-1','CMT'),
('Factory:CHP-1:6','M-F-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','Factory','CHP-1','CMT'),
('Factory:CHP-1:8','M-F-004','สื่อสารค่ามลพิษและแนวทางปฏิบัติ','Factory','CHP-1','CMT'),
('Factory:CHP-10:11','M-F-005','อนุมัติเปิดพื้นที่หรือกลับมาดำเนินงาน','Factory','CHP-10','CMC'),
('Factory:CHP-10:5','M-F-006','สั่งอพยพและปิดกั้นพื้นที่เสี่ยง','Factory','CHP-10','CMD'),
('Factory:CHP-10:3','M-F-007','ยกระดับเหตุเมื่อเกินขีดความสามารถพื้นที่','Factory','CHP-10','CMD'),
('Factory:CHP-10:2','M-F-008','ประเมินและแจ้งเหตุ · ประเมินความรุนแรงและผลกระทบ','Factory','CHP-10','CMT'),
('Factory:CHP-10:6','M-F-008','ประเมินและแจ้งเหตุ · ประเมินความรุนแรงและผลกระทบ','Factory','CHP-10','CMT'),
('Factory:CHP-10:4','M-F-009','ควบคุมการรั่วไหลตามขั้นตอนโรงงาน','Factory','CHP-10','CMT'),
('Factory:CHP-10:9','M-F-010','ฟื้นฟูและทบทวน · ยืนยันค่า LEL สอบสวน และจัดทำรายง','Factory','CHP-10','CMT'),
('Factory:CHP-10:10','M-F-010','ฟื้นฟูและทบทวน · ยืนยันค่า LEL สอบสวน และจัดทำรายง','Factory','CHP-10','CMT'),
('Factory:CHP-10:1','M-F-011','ตรวจพบและยืนยันเหตุแก๊สรั่ว','Factory','CHP-10','LRTs'),
('Factory:CHP-11:10','M-F-012','อนุมัติการกลับมาดำเนินงาน','Factory','CHP-11','CMD'),
('Factory:CHP-11:2','M-F-013','ควบคุมเหตุและความปลอดภัย · ประเมินผลกระทบ ยกระดับ และกำหนด P','Factory','CHP-11','CMT'),
('Factory:CHP-11:8','M-F-013','ควบคุมเหตุและความปลอดภัย · ประเมินผลกระทบ ยกระดับ และกำหนด P','Factory','CHP-11','CMT'),
('Factory:CHP-11:6','M-F-014','ควบคุมด้านสิ่งแวดล้อมและประสานเหตุทางน้ำ','Factory','CHP-11','CMT'),
('Factory:CHP-11:7','M-F-015','ฟื้นฟูและทบทวน · ฟื้นฟูพื้นที่ สอบสวน และกำหนดมาตร','Factory','CHP-11','CMT'),
('Factory:CHP-11:9','M-F-015','ฟื้นฟูและทบทวน · ฟื้นฟูพื้นที่ สอบสวน และกำหนดมาตร','Factory','CHP-11','CMT'),
('Factory:CHP-11:1','M-F-016','แจ้งเหตุการรั่วไหลทันที','Factory','CHP-11','LRTs'),
('Factory:CHP-11:3','M-F-017','ควบคุมเหตุและความปลอดภัย · กั้นการรั่วไหลบนพื้นและท่อระบายน้','Factory','CHP-11','LRTs'),
('Factory:CHP-11:4','M-F-017','ควบคุมเหตุและความปลอดภัย · กั้นการรั่วไหลบนพื้นและท่อระบายน้','Factory','CHP-11','LRTs'),
('Factory:CHP-11:5','M-F-018','ทำความสะอาดและรวบรวมของเสียอันตราย','Factory','CHP-11','LRTs'),
('Factory:CHP-12:3','M-F-019','ประสานงานและสั่งการ · ยกระดับเป็นมาตรการฉุกเฉินระดับองค','Factory','CHP-12','CMC'),
('Factory:CHP-12:6','M-F-019','ประสานงานและสั่งการ · ยกระดับเป็นมาตรการฉุกเฉินระดับองค','Factory','CHP-12','CMC'),
('Factory:CHP-12:4','M-F-020','จัดลำดับสินค้าคงคลังและคำสั่งซื้อลูกค้า','Factory','CHP-12','CMC'),
('Factory:CHP-12:9','M-F-021','ฟื้นฟูและทบทวน · อนุมัติกลับสู่กำลังการผลิตปกติ','Factory','CHP-12','CMC'),
('Factory:CHP-12:12','M-F-021','ฟื้นฟูและทบทวน · อนุมัติกลับสู่กำลังการผลิตปกติ','Factory','CHP-12','CMC'),
('Factory:CHP-12:10','M-F-022','ทบทวนประสิทธิภาพการตอบสนอง','Factory','CHP-12','CMD'),
('Factory:CHP-12:1','M-F-023','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตและกำหนดระดับความ','Factory','CHP-12','CMT'),
('Factory:CHP-12:11','M-F-023','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตและกำหนดระดับความ','Factory','CHP-12','CMT'),
('Factory:CHP-12:2','M-F-024','จัดลำดับการใช้ทรัพยากรในระดับสูง','Factory','CHP-12','CMT'),
('Factory:CHP-12:5','M-F-025','รักษาความต่อเนื่อง · สำรองทรัพยากรและรักษาระบบพลังงานส','Factory','CHP-12','CMT'),
('Factory:CHP-12:7','M-F-025','รักษาความต่อเนื่อง · สำรองทรัพยากรและรักษาระบบพลังงานส','Factory','CHP-12','CMT'),
('Factory:CHP-12:8','M-F-026','ยกเลิกข้อจำกัดและฟื้นฟูทรัพยากรอย่างเป็นขั้นตอน','Factory','CHP-12','CMT'),
('Factory:CHP-13:2','M-F-027','ประสานงานและสั่งการ · ประกาศเหตุวิกฤตและใช้ช่องทางสื่อส','Factory','CHP-13','CMC'),
('Factory:CHP-13:9','M-F-027','ประสานงานและสั่งการ · ประกาศเหตุวิกฤตและใช้ช่องทางสื่อส','Factory','CHP-13','CMC'),
('Factory:CHP-13:8','M-F-028','เสนอทรัพยากรเพื่อปรับปรุงความมั่นคงปลอดภัย','Factory','CHP-13','CMD'),
('Factory:CHP-13:6','M-F-029','อนุมัติการกลับมาใช้ระบบและทบทวนเหตุ','Factory','CHP-13','CMD'),
('Factory:CHP-13:1','M-F-030','ประเมินและแจ้งเหตุ · ยืนยันเหตุไซเบอร์และรายงานผลกระทบ','Factory','CHP-13','CMT'),
('Factory:CHP-13:10','M-F-030','ประเมินและแจ้งเหตุ · ยืนยันเหตุไซเบอร์และรายงานผลกระทบ','Factory','CHP-13','CMT'),
('Factory:CHP-13:3','M-F-031','ควบคุมเหตุและความปลอดภัย · แยกระบบและรักษาหลักฐานดิจิทัล','Factory','CHP-13','CMT'),
('Factory:CHP-13:4','M-F-031','ควบคุมเหตุและความปลอดภัย · แยกระบบและรักษาหลักฐานดิจิทัล','Factory','CHP-13','CMT'),
('Factory:CHP-13:5','M-F-032','ตรวจสอบข้อมูลสำรองและกู้คืนระบบสำคัญ','Factory','CHP-13','CMT'),
('Factory:CHP-13:7','M-F-033','จัดทำบทเรียนและรายการปรับปรุง','Factory','CHP-13','CMT'),
('Factory:CHP-14:5','M-F-034','ประเมินประวัติและความเสี่ยงด้านชื่อเสียง','Factory','CHP-14','CMC'),
('Factory:CHP-14:2','M-F-035','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','Factory','CHP-14','CMC'),
('Factory:CHP-14:7','M-F-035','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','Factory','CHP-14','CMC'),
('Factory:CHP-14:9','M-F-035','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','Factory','CHP-14','CMC'),
('Factory:CHP-14:14','M-F-036','อนุมัติกลยุทธ์ฟื้นฟูชื่อเสียงระยะยาว','Factory','CHP-14','CMC'),
('Factory:CHP-14:11','M-F-037','อนุมัติข้อความก่อนเผยแพร่','Factory','CHP-14','CMD'),
('Factory:CHP-14:1','M-F-038','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตชื่อเสียงและรายงา','Factory','CHP-14','CMT'),
('Factory:CHP-14:4','M-F-038','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตชื่อเสียงและรายงา','Factory','CHP-14','CMT'),
('Factory:CHP-14:3','M-F-039','รวบรวมข้อเท็จจริงและควบคุมการให้ข้อมูล','Factory','CHP-14','CMT'),
('Factory:CHP-14:6','M-F-040','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','Factory','CHP-14','CMT'),
('Factory:CHP-14:8','M-F-040','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','Factory','CHP-14','CMT'),
('Factory:CHP-14:10','M-F-041','ประสานงานและสั่งการ · จัดทำ Single Source of Truth และ ','Factory','CHP-14','CMT'),
('Factory:CHP-14:12','M-F-041','ประสานงานและสั่งการ · จัดทำ Single Source of Truth และ ','Factory','CHP-14','CMT'),
('Factory:CHP-14:13','M-F-042','แก้ไขต้นเหตุและรายงานความคืบหน้า','Factory','CHP-14','CMT'),
('Factory:CHP-2:10','M-F-043','ประสานงานและสั่งการ · อนุมัติการปิดสถานที่หรือทำงานจากบ','Factory','CHP-2','CMC'),
('Factory:CHP-2:12','M-F-043','ประสานงานและสั่งการ · อนุมัติการปิดสถานที่หรือทำงานจากบ','Factory','CHP-2','CMC'),
('Factory:CHP-2:14','M-F-044','อนุมัติการกลับสู่การทำงานปกติ','Factory','CHP-2','CMD / CMC'),
('Factory:CHP-2:8','M-F-045','ปิดและฆ่าเชื้อพื้นที่ที่เกี่ยวข้อง','Factory','CHP-2','CMD'),
('Factory:CHP-2:1','M-F-046','ประกาศมาตรการระดับเฝ้าระวัง','Factory','CHP-2','CMD'),
('Factory:CHP-2:5','M-F-047','แบ่งทีมและเปิดใช้การทำงานทางไกลบางส่วน','Factory','CHP-2','CMD'),
('Factory:CHP-2:15','M-F-048','ทบทวนผลการรับมือและปรับปรุงแผน','Factory','CHP-2','CMD'),
('Factory:CHP-2:2','M-F-049','ประเมินและแจ้งเหตุ · ตรวจสอบข้อมูลและกำหนดระดับการระบา','Factory','CHP-2','CMT'),
('Factory:CHP-2:9','M-F-049','ประเมินและแจ้งเหตุ · ตรวจสอบข้อมูลและกำหนดระดับการระบา','Factory','CHP-2','CMT'),
('Factory:CHP-2:3','M-F-050','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','Factory','CHP-2','CMT'),
('Factory:CHP-2:4','M-F-050','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','Factory','CHP-2','CMT'),
('Factory:CHP-2:7','M-F-050','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','Factory','CHP-2','CMT'),
('Factory:CHP-2:6','M-F-051','รักษาความต่อเนื่อง · รักษางานสำคัญและติดตามการปฏิบัติง','Factory','CHP-2','CMT'),
('Factory:CHP-2:11','M-F-051','รักษาความต่อเนื่อง · รักษางานสำคัญและติดตามการปฏิบัติง','Factory','CHP-2','CMT'),
('Factory:CHP-2:13','M-F-052','สื่อสาร ติดตาม และเตรียมกลับเข้าพื้นที่','Factory','CHP-2','CMT'),
('Factory:CHP-3:10','M-F-053','อนุมัติการเปิดพื้นที่และกลับมาดำเนินงาน','Factory','CHP-3','CMC'),
('Factory:CHP-3:9','M-F-054','กำหนดแผนฟื้นฟูและสถานที่ทำงานทางเลือก','Factory','CHP-3','CMD'),
('Factory:CHP-3:7','M-F-055','ฟื้นฟูและทบทวน · อนุญาตการกลับเข้าพื้นที่หลัง All ','Factory','CHP-3','CMD'),
('Factory:CHP-3:11','M-F-055','ฟื้นฟูและทบทวน · อนุญาตการกลับเข้าพื้นที่หลัง All ','Factory','CHP-3','CMD'),
('Factory:CHP-3:8','M-F-056','ประเมินความเสียหายและพื้นที่ที่ใช้งานไม่ได้','Factory','CHP-3','CMT'),
('Factory:CHP-3:4','M-F-057','ตรวจสอบบุคลากรและปิดกั้นพื้นที่','Factory','CHP-3','CMT'),
('Factory:CHP-3:2','M-F-058','ประสานงานและสั่งการ · เปิดใช้แผนอัคคีภัยและยกระดับเหตุ','Factory','CHP-3','CMT'),
('Factory:CHP-3:6','M-F-058','ประสานงานและสั่งการ · เปิดใช้แผนอัคคีภัยและยกระดับเหตุ','Factory','CHP-3','CMT'),
('Factory:CHP-3:1','M-F-059','ควบคุมเหตุและความปลอดภัย · ช่วยผู้เสี่ยงอันตรายและแจ้งเหตุเพ','Factory','CHP-3','LRTs'),
('Factory:CHP-3:3','M-F-059','ควบคุมเหตุและความปลอดภัย · ช่วยผู้เสี่ยงอันตรายและแจ้งเหตุเพ','Factory','CHP-3','LRTs'),
('Factory:CHP-3:5','M-F-060','ควบคุมเพลิงระยะเริ่มต้นเมื่อปลอดภัย','Factory','CHP-3','LRTs'),
('Factory:CHP-4:5','M-F-061','ควบคุมการปิดและเปิดพื้นที่ตามสถานการณ์','Factory','CHP-4','CMD'),
('Factory:CHP-4:8','M-F-062','ทบทวนแผนรับมือน้ำท่วมหลังเหตุ','Factory','CHP-4','CMD'),
('Factory:CHP-4:1','M-F-063','ติดตามพยากรณ์อากาศและระดับน้ำขึ้นลง','Factory','CHP-4','CMT'),
('Factory:CHP-4:3','M-F-064','ควบคุมเหตุและความปลอดภัย · ตรวจสอบระบบระบายน้ำและโครงสร้างพื','Factory','CHP-4','CMT'),
('Factory:CHP-4:4','M-F-064','ควบคุมเหตุและความปลอดภัย · ตรวจสอบระบบระบายน้ำและโครงสร้างพื','Factory','CHP-4','CMT'),
('Factory:CHP-4:6','M-F-064','ควบคุมเหตุและความปลอดภัย · ตรวจสอบระบบระบายน้ำและโครงสร้างพื','Factory','CHP-4','CMT'),
('Factory:CHP-4:2','M-F-065','เตรียมอุปกรณ์ป้องกันน้ำท่วมให้พร้อมใช้งาน','Factory','CHP-4','CMT'),
('Factory:CHP-4:7','M-F-066','สำรวจความเสียหาย ประกันภัย และทำความสะอาด','Factory','CHP-4','CMT'),
('Factory:CHP-5:4','M-F-067','ประสานการแพทย์ฉุกเฉินและพื้นที่ปฐมพยาบาล','Factory','CHP-5','CMD'),
('Factory:CHP-5:8','M-F-068','ดำเนินการสื่อสารภาวะวิกฤต','Factory','CHP-5','CMD'),
('Factory:CHP-5:6','M-F-069','กำหนดรูปแบบการดำเนินงานระหว่างพื้นที่ไม่พร้อม','Factory','CHP-5','CMD'),
('Factory:CHP-5:2','M-F-070','ประเมินและแจ้งเหตุ · ตรวจสอบพนักงานและติดตามผู้ขาดการต','Factory','CHP-5','CMT'),
('Factory:CHP-5:5','M-F-070','ประเมินและแจ้งเหตุ · ตรวจสอบพนักงานและติดตามผู้ขาดการต','Factory','CHP-5','CMT'),
('Factory:CHP-5:7','M-F-070','ประเมินและแจ้งเหตุ · ตรวจสอบพนักงานและติดตามผู้ขาดการต','Factory','CHP-5','CMT'),
('Factory:CHP-5:1','M-F-071','ควบคุมเหตุและความปลอดภัย · อพยพเมื่ออาคารหรือระบบมีความเสียห','Factory','CHP-5','CMT'),
('Factory:CHP-5:3','M-F-071','ควบคุมเหตุและความปลอดภัย · อพยพเมื่ออาคารหรือระบบมีความเสียห','Factory','CHP-5','CMT'),
('Factory:CHP-6:3','M-F-072','ประเมินระดับภัยคุกคาม','Factory','CHP-6','CMD'),
('Factory:CHP-6:7','M-F-073','จัดตั้งศูนย์บัญชาการเหตุการณ์','Factory','CHP-6','CMD'),
('Factory:CHP-6:9','M-F-074','อนุญาตกลับเข้าพื้นที่หลัง All Clear','Factory','CHP-6','CMD'),
('Factory:CHP-6:6','M-F-075','ให้ข้อมูลเจ้าหน้าที่และบริหารการอพยพ','Factory','CHP-6','CMT'),
('Factory:CHP-6:4','M-F-076','ประสานงานและสั่งการ · ประสานตำรวจเข้าควบคุมสถานการณ์','Factory','CHP-6','CMT'),
('Factory:CHP-6:8','M-F-076','ประสานงานและสั่งการ · ประสานตำรวจเข้าควบคุมสถานการณ์','Factory','CHP-6','CMT'),
('Factory:CHP-6:10','M-F-077','ฟื้นฟูพื้นที่และทบทวนเหตุการณ์','Factory','CHP-6','CMT'),
('Factory:CHP-6:1','M-F-078','รับสายข่มขู่และรวบรวมข้อมูลสำคัญ','Factory','CHP-6','LRTs'),
('Factory:CHP-6:2','M-F-079','ควบคุมเหตุและความปลอดภัย · รักษาหลักฐาน แจ้งเหตุ และคงการติด','Factory','CHP-6','LRTs'),
('Factory:CHP-6:5','M-F-079','ควบคุมเหตุและความปลอดภัย · รักษาหลักฐาน แจ้งเหตุ และคงการติด','Factory','CHP-6','LRTs'),
('Factory:CHP-7:11','M-F-080','อนุมัติการปิดสถานที่และลำดับงานสำคัญ','Factory','CHP-7','CMC'),
('Factory:CHP-7:16','M-F-081','อนุมัติเปิดสถานที่และฟื้นฟูระยะยาว','Factory','CHP-7','CMC'),
('Factory:CHP-7:13','M-F-082','ประเมินและเสนอการอพยพบุคลากรต่างชาติ','Factory','CHP-7','CMD'),
('Factory:CHP-7:5','M-F-083','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','Factory','CHP-7','CMD'),
('Factory:CHP-7:7','M-F-083','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','Factory','CHP-7','CMD'),
('Factory:CHP-7:9','M-F-083','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','Factory','CHP-7','CMD'),
('Factory:CHP-7:1','M-F-084','ประเมินและแจ้งเหตุ · ประเมินระดับความเสี่ยงของการชุมนุ','Factory','CHP-7','CMT'),
('Factory:CHP-7:3','M-F-084','ประเมินและแจ้งเหตุ · ประเมินระดับความเสี่ยงของการชุมนุ','Factory','CHP-7','CMT'),
('Factory:CHP-7:4','M-F-085','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','Factory','CHP-7','CMT'),
('Factory:CHP-7:6','M-F-085','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','Factory','CHP-7','CMT'),
('Factory:CHP-7:10','M-F-086','ควบคุมเหตุและความปลอดภัย · ปกป้องบุคลากรและทรัพย์สินสำคัญ','Factory','CHP-7','CMT'),
('Factory:CHP-7:14','M-F-086','ควบคุมเหตุและความปลอดภัย · ปกป้องบุคลากรและทรัพย์สินสำคัญ','Factory','CHP-7','CMT'),
('Factory:CHP-7:8','M-F-087','รายงานภัยคุกคามและประสานตำรวจ','Factory','CHP-7','CMT'),
('Factory:CHP-7:12','M-F-088','ดำเนินการทำงานจากบ้านและแบ่งทีม','Factory','CHP-7','CMT'),
('Factory:CHP-7:15','M-F-089','ประเมินความเสียหายและจัดทำแผนฟื้นฟู','Factory','CHP-7','CMT'),
('Factory:CHP-7:2','M-F-090','เฝ้าระวัง บันทึก และยกระดับเหตุในพื้นที่','Factory','CHP-7','LRTs'),
('Factory:CHP-8:4','M-F-091','อนุมัติให้กลับบ้านหรือทำงานทางไกล','Factory','CHP-8','CMC'),
('Factory:CHP-8:10','M-F-092','อนุญาตกลับเข้าปฏิบัติงาน','Factory','CHP-8','CMD'),
('Factory:CHP-8:1','M-F-093','ประเมินและแจ้งเหตุ · ติดตามพายุและกำหนดระดับเตือนภัย','Factory','CHP-8','CMT'),
('Factory:CHP-8:9','M-F-093','ประเมินและแจ้งเหตุ · ติดตามพายุและกำหนดระดับเตือนภัย','Factory','CHP-8','CMT'),
('Factory:CHP-8:5','M-F-094','ควบคุมเหตุและความปลอดภัย · หยุดงานภายนอกและปกป้องบุคลากรประจ','Factory','CHP-8','CMT'),
('Factory:CHP-8:7','M-F-094','ควบคุมเหตุและความปลอดภัย · หยุดงานภายนอกและปกป้องบุคลากรประจ','Factory','CHP-8','CMT'),
('Factory:CHP-8:2','M-F-095','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','Factory','CHP-8','CMT'),
('Factory:CHP-8:3','M-F-095','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','Factory','CHP-8','CMT'),
('Factory:CHP-8:8','M-F-095','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','Factory','CHP-8','CMT'),
('Factory:CHP-8:11','M-F-096','สื่อสารการกลับเข้าพื้นที่และทบทวนข้อกำหนด','Factory','CHP-8','CMT'),
('Factory:CHP-8:6','M-F-097','ตรวจสอบจำนวนและความปลอดภัยของพนักงาน','Factory','CHP-8','LRTs'),
('Factory:CHP-9:10','M-F-098','อนุมัติเปิดพื้นที่และกลับมาดำเนินงาน','Factory','CHP-9','CMC'),
('Factory:CHP-9:6','M-F-099','รอ All Clear ก่อนอนุญาตเคลื่อนย้าย','Factory','CHP-9','CMD'),
('Factory:CHP-9:8','M-F-100','ทบทวนการตอบสนองหลังเหตุ','Factory','CHP-9','CMD'),
('Factory:CHP-9:2','M-F-101','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','Factory','CHP-9','CMT'),
('Factory:CHP-9:4','M-F-101','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','Factory','CHP-9','CMT'),
('Factory:CHP-9:5','M-F-101','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','Factory','CHP-9','CMT'),
('Factory:CHP-9:7','M-F-102','ฟื้นฟูและทบทวน · ตรวจสอบพื้นที่และดูแลผู้ได้รับผลก','Factory','CHP-9','CMT'),
('Factory:CHP-9:9','M-F-102','ฟื้นฟูและทบทวน · ตรวจสอบพื้นที่และดูแลผู้ได้รับผลก','Factory','CHP-9','CMT'),
('Factory:CHP-9:3','M-F-103','หนี ซ่อน และรายงานเมื่อปลอดภัย','Factory','CHP-9','LRTs'),
('Factory:CHP-9:1','M-F-104','แจ้งตำรวจและยกระดับเหตุ','Factory','CHP-9','LRTs'),
('HO:CHP-1:5','M-H-001','ประสานงานและสั่งการ · สั่งลดงานที่ใช้แรงกลางแจ้ง','HO','CHP-1','CMD'),
('HO:CHP-1:7','M-H-001','ประสานงานและสั่งการ · สั่งลดงานที่ใช้แรงกลางแจ้ง','HO','CHP-1','CMD'),
('HO:CHP-1:1','M-H-002','ประเมินและแจ้งเหตุ · ประเมินระดับมลพิษและพื้นที่ที่ได้','HO','CHP-1','CMT'),
('HO:CHP-1:9','M-H-002','ประเมินและแจ้งเหตุ · ประเมินระดับมลพิษและพื้นที่ที่ได้','HO','CHP-1','CMT'),
('HO:CHP-1:2','M-H-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','HO','CHP-1','CMT'),
('HO:CHP-1:3','M-H-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','HO','CHP-1','CMT'),
('HO:CHP-1:4','M-H-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','HO','CHP-1','CMT'),
('HO:CHP-1:6','M-H-003','ควบคุมเหตุและความปลอดภัย · ระบุพนักงานกลุ่มเปราะบาง','HO','CHP-1','CMT'),
('HO:CHP-1:8','M-H-004','สื่อสารค่ามลพิษและแนวทางปฏิบัติ','HO','CHP-1','CMT'),
('HO:CHP-12:3','M-H-005','ประสานงานและสั่งการ · ยกระดับเป็นมาตรการฉุกเฉินระดับองค','HO','CHP-12','CMC'),
('HO:CHP-12:6','M-H-005','ประสานงานและสั่งการ · ยกระดับเป็นมาตรการฉุกเฉินระดับองค','HO','CHP-12','CMC'),
('HO:CHP-12:4','M-H-006','จัดลำดับสินค้าคงคลังและคำสั่งซื้อลูกค้า','HO','CHP-12','CMC'),
('HO:CHP-12:9','M-H-007','ฟื้นฟูและทบทวน · อนุมัติกลับสู่กำลังการผลิตปกติ','HO','CHP-12','CMC'),
('HO:CHP-12:12','M-H-007','ฟื้นฟูและทบทวน · อนุมัติกลับสู่กำลังการผลิตปกติ','HO','CHP-12','CMC'),
('HO:CHP-12:10','M-H-008','ทบทวนประสิทธิภาพการตอบสนอง','HO','CHP-12','CMD'),
('HO:CHP-12:1','M-H-009','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตและกำหนดระดับความ','HO','CHP-12','CMT'),
('HO:CHP-12:11','M-H-009','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตและกำหนดระดับความ','HO','CHP-12','CMT'),
('HO:CHP-12:2','M-H-010','รักษาความต่อเนื่อง · จัดลำดับการใช้ทรัพยากรในระดับสูง','HO','CHP-12','CMT'),
('HO:CHP-12:5','M-H-010','รักษาความต่อเนื่อง · จัดลำดับการใช้ทรัพยากรในระดับสูง','HO','CHP-12','CMT'),
('HO:CHP-12:7','M-H-010','รักษาความต่อเนื่อง · จัดลำดับการใช้ทรัพยากรในระดับสูง','HO','CHP-12','CMT'),
('HO:CHP-12:8','M-H-011','ยกเลิกข้อจำกัดและฟื้นฟูทรัพยากรอย่างเป็นขั้นตอน','HO','CHP-12','CMT'),
('HO:CHP-13:2','M-H-012','ประสานงานและสั่งการ · ประกาศเหตุวิกฤตและใช้ช่องทางสื่อส','HO','CHP-13','CMC'),
('HO:CHP-13:9','M-H-012','ประสานงานและสั่งการ · ประกาศเหตุวิกฤตและใช้ช่องทางสื่อส','HO','CHP-13','CMC'),
('HO:CHP-13:8','M-H-013','เสนอทรัพยากรเพื่อปรับปรุงความมั่นคงปลอดภัย','HO','CHP-13','CMD'),
('HO:CHP-13:6','M-H-014','อนุมัติการกลับมาใช้ระบบและทบทวนเหตุ','HO','CHP-13','CMD'),
('HO:CHP-13:1','M-H-015','ประเมินและแจ้งเหตุ · ยืนยันเหตุไซเบอร์และรายงานผลกระทบ','HO','CHP-13','CMT'),
('HO:CHP-13:10','M-H-015','ประเมินและแจ้งเหตุ · ยืนยันเหตุไซเบอร์และรายงานผลกระทบ','HO','CHP-13','CMT'),
('HO:CHP-13:3','M-H-016','ควบคุมเหตุและความปลอดภัย · แยกระบบและรักษาหลักฐานดิจิทัล','HO','CHP-13','CMT'),
('HO:CHP-13:4','M-H-016','ควบคุมเหตุและความปลอดภัย · แยกระบบและรักษาหลักฐานดิจิทัล','HO','CHP-13','CMT'),
('HO:CHP-13:5','M-H-017','ตรวจสอบข้อมูลสำรองและกู้คืนระบบสำคัญ','HO','CHP-13','CMT'),
('HO:CHP-13:7','M-H-018','จัดทำบทเรียนและรายการปรับปรุง','HO','CHP-13','CMT'),
('HO:CHP-14:5','M-H-019','ประเมินประวัติและความเสี่ยงด้านชื่อเสียง','HO','CHP-14','CMC'),
('HO:CHP-14:2','M-H-020','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','HO','CHP-14','CMC'),
('HO:CHP-14:7','M-H-020','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','HO','CHP-14','CMC'),
('HO:CHP-14:9','M-H-020','ประสานงานและสั่งการ · เรียกประชุมกำหนดทิศทางการตอบสนอง','HO','CHP-14','CMC'),
('HO:CHP-14:14','M-H-021','อนุมัติกลยุทธ์ฟื้นฟูชื่อเสียงระยะยาว','HO','CHP-14','CMC'),
('HO:CHP-14:11','M-H-022','อนุมัติข้อความก่อนเผยแพร่','HO','CHP-14','CMD'),
('HO:CHP-14:1','M-H-023','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตชื่อเสียงและรายงา','HO','CHP-14','CMT'),
('HO:CHP-14:4','M-H-023','ประเมินและแจ้งเหตุ · เปิดประเมินวิกฤตชื่อเสียงและรายงา','HO','CHP-14','CMT'),
('HO:CHP-14:3','M-H-024','รวบรวมข้อเท็จจริงและควบคุมการให้ข้อมูล','HO','CHP-14','CMT'),
('HO:CHP-14:6','M-H-025','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','HO','CHP-14','CMT'),
('HO:CHP-14:8','M-H-025','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','HO','CHP-14','CMT'),
('HO:CHP-14:10','M-H-025','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','HO','CHP-14','CMT'),
('HO:CHP-14:12','M-H-025','ประสานงานและสั่งการ · กำหนดกลยุทธ์ สารหลัก และผู้มีส่วน','HO','CHP-14','CMT'),
('HO:CHP-14:13','M-H-026','แก้ไขต้นเหตุและรายงานความคืบหน้า','HO','CHP-14','CMT'),
('HO:CHP-2:10','M-H-027','อนุมัติการปิดสถานที่หรือทำงานจากบ้านเต็มรูปแบบ','HO','CHP-2','CMC'),
('HO:CHP-2:12','M-H-028','อนุมัติการกลับสู่การทำงานปกติ','HO','CHP-2','CMD / CMC'),
('HO:CHP-2:8','M-H-029','ปิดและฆ่าเชื้อพื้นที่ที่เกี่ยวข้อง','HO','CHP-2','CMD'),
('HO:CHP-2:1','M-H-030','ประกาศมาตรการระดับเฝ้าระวัง','HO','CHP-2','CMD'),
('HO:CHP-2:5','M-H-031','แบ่งทีมและเปิดใช้การทำงานทางไกลบางส่วน','HO','CHP-2','CMD'),
('HO:CHP-2:13','M-H-032','ทบทวนผลการรับมือและปรับปรุงแผน','HO','CHP-2','CMD'),
('HO:CHP-2:2','M-H-033','ประเมินและแจ้งเหตุ · ตรวจสอบข้อมูลและกำหนดระดับการระบา','HO','CHP-2','CMT'),
('HO:CHP-2:9','M-H-033','ประเมินและแจ้งเหตุ · ตรวจสอบข้อมูลและกำหนดระดับการระบา','HO','CHP-2','CMT'),
('HO:CHP-2:3','M-H-034','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','HO','CHP-2','CMT'),
('HO:CHP-2:4','M-H-034','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','HO','CHP-2','CMT'),
('HO:CHP-2:7','M-H-034','ควบคุมเหตุและความปลอดภัย · แยกผู้มีอาการและแจ้งเหตุทันที','HO','CHP-2','CMT'),
('HO:CHP-2:6','M-H-035','รักษางานสำคัญและติดตามการปฏิบัติงาน','HO','CHP-2','CMT'),
('HO:CHP-2:11','M-H-036','สื่อสาร ติดตาม และเตรียมกลับเข้าพื้นที่','HO','CHP-2','CMT'),
('HO:CHP-3:10','M-H-037','อนุมัติการเปิดพื้นที่และกลับมาดำเนินงาน','HO','CHP-3','CMC'),
('HO:CHP-3:9','M-H-038','กำหนดแผนฟื้นฟูและสถานที่ทำงานทางเลือก','HO','CHP-3','CMD'),
('HO:CHP-3:7','M-H-039','ฟื้นฟูและทบทวน · อนุญาตการกลับเข้าพื้นที่หลัง All ','HO','CHP-3','CMD'),
('HO:CHP-3:11','M-H-039','ฟื้นฟูและทบทวน · อนุญาตการกลับเข้าพื้นที่หลัง All ','HO','CHP-3','CMD'),
('HO:CHP-3:8','M-H-040','ประเมินความเสียหายและพื้นที่ที่ใช้งานไม่ได้','HO','CHP-3','CMT'),
('HO:CHP-3:4','M-H-041','ตรวจสอบบุคลากรและปิดกั้นพื้นที่','HO','CHP-3','CMT'),
('HO:CHP-3:2','M-H-042','ประสานงานและสั่งการ · เปิดใช้แผนอัคคีภัยและยกระดับเหตุ','HO','CHP-3','CMT'),
('HO:CHP-3:6','M-H-042','ประสานงานและสั่งการ · เปิดใช้แผนอัคคีภัยและยกระดับเหตุ','HO','CHP-3','CMT'),
('HO:CHP-3:1','M-H-043','ควบคุมเหตุและความปลอดภัย · ช่วยผู้เสี่ยงอันตรายและแจ้งเหตุเพ','HO','CHP-3','LRTs'),
('HO:CHP-3:3','M-H-043','ควบคุมเหตุและความปลอดภัย · ช่วยผู้เสี่ยงอันตรายและแจ้งเหตุเพ','HO','CHP-3','LRTs'),
('HO:CHP-3:5','M-H-043','ควบคุมเหตุและความปลอดภัย · ช่วยผู้เสี่ยงอันตรายและแจ้งเหตุเพ','HO','CHP-3','LRTs'),
('HO:CHP-4:6','M-H-044','สั่งทำงานจากบ้าน','HO','CHP-4','CMC'),
('HO:CHP-4:8','M-H-045','ควบคุมการปิดและเปิดพื้นที่ตามสถานการณ์','HO','CHP-4','CMD'),
('HO:CHP-4:10','M-H-046','ทบทวนแผนรับมือน้ำท่วมหลังเหตุ','HO','CHP-4','CMD'),
('HO:CHP-4:1','M-H-047','ประเมินและแจ้งเหตุ · ติดตามคำเตือนน้ำท่วมและประเมินแนว','HO','CHP-4','CMT'),
('HO:CHP-4:3','M-H-047','ประเมินและแจ้งเหตุ · ติดตามคำเตือนน้ำท่วมและประเมินแนว','HO','CHP-4','CMT'),
('HO:CHP-4:4','M-H-048','ลดการปฏิบัติงานและให้พนักงานกลับก่อนเวลา','HO','CHP-4','CMT'),
('HO:CHP-4:7','M-H-049','ตรวจสอบสถานะและสื่อสารกับพนักงาน','HO','CHP-4','CMT'),
('HO:CHP-4:2','M-H-050','รักษาความต่อเนื่อง · ตรวจสอบมาตรการอาคารและความพร้อมงา','HO','CHP-4','CMT'),
('HO:CHP-4:5','M-H-050','รักษาความต่อเนื่อง · ตรวจสอบมาตรการอาคารและความพร้อมงา','HO','CHP-4','CMT'),
('HO:CHP-4:9','M-H-051','สำรวจความเสียหาย ประกันภัย และทำความสะอาด','HO','CHP-4','CMT'),
('HO:CHP-5:6','M-H-052','อนุมัติการทำงานจากบ้าน','HO','CHP-5','CMC'),
('HO:CHP-5:4','M-H-053','ประสานการแพทย์ฉุกเฉินและพื้นที่ปฐมพยาบาล','HO','CHP-5','CMD'),
('HO:CHP-5:8','M-H-054','ดำเนินการสื่อสารภาวะวิกฤต','HO','CHP-5','CMD'),
('HO:CHP-5:2','M-H-055','ประเมินและแจ้งเหตุ · ตรวจสอบพนักงานและติดตามผู้ขาดการต','HO','CHP-5','CMT'),
('HO:CHP-5:5','M-H-055','ประเมินและแจ้งเหตุ · ตรวจสอบพนักงานและติดตามผู้ขาดการต','HO','CHP-5','CMT'),
('HO:CHP-5:1','M-H-056','ควบคุมเหตุและความปลอดภัย · อพยพเมื่ออาคารหรือระบบมีความเสียห','HO','CHP-5','CMT'),
('HO:CHP-5:3','M-H-056','ควบคุมเหตุและความปลอดภัย · อพยพเมื่ออาคารหรือระบบมีความเสียห','HO','CHP-5','CMT'),
('HO:CHP-5:7','M-H-057','ฟื้นฟูงานสำคัญและบันทึกความเสียหาย','HO','CHP-5','CMT'),
('HO:CHP-6:3','M-H-058','ประเมินระดับภัยคุกคาม','HO','CHP-6','CMD'),
('HO:CHP-6:7','M-H-059','จัดตั้งศูนย์บัญชาการเหตุการณ์','HO','CHP-6','CMD'),
('HO:CHP-6:9','M-H-060','อนุญาตกลับเข้าพื้นที่หลัง All Clear','HO','CHP-6','CMD'),
('HO:CHP-6:6','M-H-061','ให้ข้อมูลเจ้าหน้าที่และบริหารการอพยพ','HO','CHP-6','CMT'),
('HO:CHP-6:4','M-H-062','ประสานงานและสั่งการ · ประสานตำรวจเข้าควบคุมสถานการณ์','HO','CHP-6','CMT'),
('HO:CHP-6:8','M-H-062','ประสานงานและสั่งการ · ประสานตำรวจเข้าควบคุมสถานการณ์','HO','CHP-6','CMT'),
('HO:CHP-6:10','M-H-063','ฟื้นฟูพื้นที่และทบทวนเหตุการณ์','HO','CHP-6','CMT'),
('HO:CHP-6:1','M-H-064','รับสายข่มขู่และรวบรวมข้อมูลสำคัญ','HO','CHP-6','LRTs'),
('HO:CHP-6:2','M-H-065','ควบคุมเหตุและความปลอดภัย · รักษาหลักฐาน แจ้งเหตุ และคงการติด','HO','CHP-6','LRTs'),
('HO:CHP-6:5','M-H-065','ควบคุมเหตุและความปลอดภัย · รักษาหลักฐาน แจ้งเหตุ และคงการติด','HO','CHP-6','LRTs'),
('HO:CHP-7:11','M-H-066','อนุมัติการปิดสถานที่และลำดับงานสำคัญ','HO','CHP-7','CMC'),
('HO:CHP-7:16','M-H-067','อนุมัติเปิดสถานที่และฟื้นฟูระยะยาว','HO','CHP-7','CMC'),
('HO:CHP-7:13','M-H-068','ประเมินและเสนอการอพยพบุคลากรต่างชาติ','HO','CHP-7','CMD'),
('HO:CHP-7:5','M-H-069','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','HO','CHP-7','CMD'),
('HO:CHP-7:7','M-H-069','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','HO','CHP-7','CMD'),
('HO:CHP-7:9','M-H-069','ประสานงานและสั่งการ · สั่งปิดอาคารหรืออพยพ','HO','CHP-7','CMD'),
('HO:CHP-7:1','M-H-070','ประเมินและแจ้งเหตุ · ประเมินระดับความเสี่ยงของการชุมนุ','HO','CHP-7','CMT'),
('HO:CHP-7:3','M-H-070','ประเมินและแจ้งเหตุ · ประเมินระดับความเสี่ยงของการชุมนุ','HO','CHP-7','CMT'),
('HO:CHP-7:4','M-H-071','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','HO','CHP-7','CMT'),
('HO:CHP-7:6','M-H-071','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','HO','CHP-7','CMT'),
('HO:CHP-7:10','M-H-071','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','HO','CHP-7','CMT'),
('HO:CHP-7:14','M-H-071','ควบคุมเหตุและความปลอดภัย · ควบคุมการเข้าออกและเตรียมความต่อเ','HO','CHP-7','CMT'),
('HO:CHP-7:8','M-H-072','รายงานภัยคุกคามและประสานตำรวจ','HO','CHP-7','CMT'),
('HO:CHP-7:12','M-H-073','ดำเนินการทำงานจากบ้านและแบ่งทีม','HO','CHP-7','CMT'),
('HO:CHP-7:15','M-H-074','ประเมินความเสียหายและจัดทำแผนฟื้นฟู','HO','CHP-7','CMT'),
('HO:CHP-7:2','M-H-075','เฝ้าระวัง บันทึก และยกระดับเหตุในพื้นที่','HO','CHP-7','LRTs'),
('HO:CHP-8:4','M-H-076','อนุมัติให้กลับบ้านหรือทำงานทางไกล','HO','CHP-8','CMC'),
('HO:CHP-8:10','M-H-077','อนุญาตกลับเข้าปฏิบัติงาน','HO','CHP-8','CMD'),
('HO:CHP-8:1','M-H-078','ประเมินและแจ้งเหตุ · ติดตามพายุและกำหนดระดับเตือนภัย','HO','CHP-8','CMT'),
('HO:CHP-8:9','M-H-078','ประเมินและแจ้งเหตุ · ติดตามพายุและกำหนดระดับเตือนภัย','HO','CHP-8','CMT'),
('HO:CHP-8:5','M-H-079','ควบคุมเหตุและความปลอดภัย · หยุดงานภายนอกและปกป้องบุคลากรประจ','HO','CHP-8','CMT'),
('HO:CHP-8:7','M-H-079','ควบคุมเหตุและความปลอดภัย · หยุดงานภายนอกและปกป้องบุคลากรประจ','HO','CHP-8','CMT'),
('HO:CHP-8:2','M-H-080','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','HO','CHP-8','CMT'),
('HO:CHP-8:3','M-H-080','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','HO','CHP-8','CMT'),
('HO:CHP-8:8','M-H-080','รักษาความต่อเนื่อง · ตรวจสอบระบบสำรองและจัดเก็บทรัพย์ส','HO','CHP-8','CMT'),
('HO:CHP-8:11','M-H-081','สื่อสารการกลับเข้าพื้นที่และทบทวนข้อกำหนด','HO','CHP-8','CMT'),
('HO:CHP-8:6','M-H-082','ตรวจสอบจำนวนและความปลอดภัยของพนักงาน','HO','CHP-8','LRTs'),
('HO:CHP-9:10','M-H-083','อนุมัติเปิดพื้นที่และกลับมาดำเนินงาน','HO','CHP-9','CMC'),
('HO:CHP-9:6','M-H-084','รอ All Clear ก่อนอนุญาตเคลื่อนย้าย','HO','CHP-9','CMD'),
('HO:CHP-9:8','M-H-085','ทบทวนการตอบสนองหลังเหตุ','HO','CHP-9','CMD'),
('HO:CHP-9:2','M-H-086','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','HO','CHP-9','CMT'),
('HO:CHP-9:4','M-H-086','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','HO','CHP-9','CMT'),
('HO:CHP-9:5','M-H-086','ประสานงานและสั่งการ · เปิดใช้แผนและแจ้งเตือนพนักงาน','HO','CHP-9','CMT'),
('HO:CHP-9:7','M-H-087','ฟื้นฟูและทบทวน · ตรวจสอบพื้นที่และดูแลผู้ได้รับผลก','HO','CHP-9','CMT'),
('HO:CHP-9:9','M-H-087','ฟื้นฟูและทบทวน · ตรวจสอบพื้นที่และดูแลผู้ได้รับผลก','HO','CHP-9','CMT'),
('HO:CHP-9:3','M-H-088','หนี ซ่อน และรายงานเมื่อปลอดภัย','HO','CHP-9','LRTs'),
('HO:CHP-9:1','M-H-089','แจ้งตำรวจและยกระดับเหตุ','HO','CHP-9','LRTs');
DO $check$ BEGIN
 IF (SELECT count(*) FROM bcp_private.web_macro_map_v2)<>287 OR
    (SELECT count(DISTINCT macro_id) FROM bcp_private.web_macro_map_v2)<>193 OR
    EXISTS (SELECT 1 FROM bcp_private.web_macro_map_v2 m JOIN bcp_private.action_master a USING(card_key)
      WHERE (m.site_type,m.chp_code,m.owner_label) IS DISTINCT FROM (a.site_type,a.chp_code,a.owner_label)) THEN
  RAISE EXCEPTION 'BCP_V2_MACRO_MAP_INVALID';
 END IF;
END $check$;

CREATE OR REPLACE FUNCTION bcp_private.web_lock_round_internal(p_room_id uuid, p_actor_member_id uuid, p_require_ready boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_ready integer;
  v_roles integer;
  v_has_twist boolean;
  v_round_loss integer:=0;
  v_bc_after integer;
  v_cash_used bigint:=0;
  v_cash_after bigint;
  v_outcome text;
  v_chp record;
  v_deck public.bcp_web_decks;
  v_expected_count integer;
  v_active_count integer;
  v_missing_loss integer;
  v_wasted_loss integer;
  v_chp_loss integer;
  v_missing_cards jsonb;
  v_wasted_cards jsonb;
  v_expected_details jsonb:='[]'::jsonb;
  v_extra_chps jsonb:='[]'::jsonb;
  v_details jsonb;
  v_result public.bcp_web_round_results;
  v_next_round smallint;
begin
  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;

  if exists(
    select 1
    from public.bcp_web_round_results
    where room_id=p_room_id and round_no=v_room.current_round
  ) then
    raise exception 'ROUND_ALREADY_LOCKED';
  end if;

  select count(*) into v_roles
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;

  if v_roles<>5 then
    raise exception 'ALL_5_ROLES_REQUIRED';
  end if;

  if p_require_ready then
    select count(*) into v_ready
    from public.bcp_web_members
    where room_id=p_room_id
      and role_key is not null and left_at is null
      and ready_to_lock;
    if v_ready<>5 then
      raise exception 'ALL_5_PLAYERS_MUST_BE_READY';
    end if;
  end if;

  select (twist_story is not null and btrim(twist_story)<>'')
  into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set
    and round_no=v_room.current_round;

  if coalesce(v_has_twist,false) and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3) then
    raise exception 'TWIST_MUST_BE_REVEALED_BEFORE_LOCK';
  end if;

  for v_chp in
    select *
    from bcp_private.scenario_chps s
    where s.scenario_set=v_room.scenario_set
      and s.round_no=v_room.current_round
      and (
        s.source='Base'
        or (v_room.twist_revealed and s.source in ('Twist','Base + Twist Upgrade'))
      )
    order by s.site,s.chp_code
  loop
    v_deck:=null;
    v_missing_loss:=0;
    v_wasted_loss:=0;
    v_chp_loss:=0;
    v_missing_cards:='[]'::jsonb;
    v_wasted_cards:='[]'::jsonb;

    select count(*) into v_expected_count
    from bcp_private.scenario_actions sa
    where sa.scenario_set=v_room.scenario_set
      and sa.round_no=v_room.current_round
      and sa.site=v_chp.site
      and sa.chp_code=v_chp.chp_code
      and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'));

    select count(*) into v_active_count
    from public.bcp_web_placements p
    join bcp_private.action_master a on a.card_key=p.card_key
    where p.room_id=p_room_id
      and p.round_no=v_room.current_round
      and p.site=v_chp.site
      and p.removed_at is null
      and a.chp_code=v_chp.chp_code;

    select * into v_deck
    from public.bcp_web_decks d
    where d.room_id=p_room_id
      and d.round_no=v_room.current_round
      and d.site=v_chp.site
      and d.chp_code=v_chp.chp_code
    limit 1;

    if v_expected_count=0 then
      -- Some source CHP/levels intentionally require no Action Cards.
      v_chp_loss:=0;
    elsif v_active_count=0 then
      -- No response at all for an expected CHP = full failure.
      v_missing_loss:=v_chp.full_failure_loss;
      v_chp_loss:=v_chp.full_failure_loss;
      -- ARV-29 has optional escalation actions: never penalize untriggered cards.
      if v_room.scenario_set=3 then
        select least(12,coalesce(sum(sa.bc_loss),0))::integer into v_chp_loss
        from bcp_private.scenario_actions sa
        where sa.scenario_set=v_room.scenario_set
          and sa.round_no=v_room.current_round
          and sa.site=v_chp.site
          and sa.chp_code=v_chp.chp_code
          and (sa.source=v_chp.source or
            (v_room.current_round=3 and v_room.twist_revealed
             and v_chp.source='Base' and sa.source='Twist'));
        v_missing_loss:=v_chp_loss;
      end if;

      select coalesce(jsonb_agg(sa.card_key order by sa.seq),'[]'::jsonb)
      into v_missing_cards
      from bcp_private.scenario_actions sa
      where sa.scenario_set=v_room.scenario_set
        and sa.round_no=v_room.current_round
        and sa.site=v_chp.site
        and sa.chp_code=v_chp.chp_code
        and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'));
    else
      select
        coalesce(sum(sa.bc_loss),0),
        coalesce(
          jsonb_agg(sa.card_key order by sa.seq) filter(where p.id is null),
          '[]'::jsonb
        )
      into v_missing_loss,v_missing_cards
      from bcp_private.scenario_actions sa
      left join public.bcp_web_placements p
        on p.room_id=p_room_id
       and p.round_no=v_room.current_round
       and p.site=v_chp.site
       and p.card_key=sa.card_key
       and p.removed_at is null
      where sa.scenario_set=v_room.scenario_set
        and sa.round_no=v_room.current_round
        and sa.site=v_chp.site
        and sa.chp_code=v_chp.chp_code
        and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'))
        and p.id is null;

      select
        coalesce(sum(x.bc_loss),0),
        coalesce(jsonb_agg(x.card_key order by x.position),'[]'::jsonb)
      into v_wasted_loss,v_wasted_cards
      from (
        select sa.card_key,sa.bc_loss,p.position
        from bcp_private.scenario_actions sa
        join public.bcp_web_placements p
          on p.room_id=p_room_id
         and p.round_no=v_room.current_round
         and p.site=v_chp.site
         and p.card_key=sa.card_key
         and p.removed_at is null
        where sa.scenario_set=v_room.scenario_set
          and sa.round_no=v_room.current_round
          and sa.site=v_chp.site
          and sa.chp_code=v_chp.chp_code
          and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'))
          and exists(
            select 1
            from bcp_private.scenario_actions sb
            join public.bcp_web_placements pb
              on pb.room_id=p_room_id
             and pb.round_no=v_room.current_round
             and pb.site=v_chp.site
             and pb.card_key=sb.card_key
             and pb.removed_at is null
            where sb.scenario_set=sa.scenario_set
              and sb.round_no=sa.round_no
              and sb.site=sa.site
              and sb.chp_code=sa.chp_code
              and sb.source=sa.source
              and sb.card_key<>sa.card_key
              and (
                (sa.seq<sb.seq and p.position>pb.position)
                or (sa.seq>sb.seq and p.position<pb.position)
              )
          )
      ) x;

      v_chp_loss:=least(
        v_chp.full_failure_loss,
        coalesce(v_missing_loss,0)+coalesce(v_wasted_loss,0)
      );
    end if;

    v_round_loss:=v_round_loss+coalesce(v_chp_loss,0);

    v_expected_details:=v_expected_details || jsonb_build_array(jsonb_build_object(
      'site',v_chp.site,
      'chp_code',v_chp.chp_code,
      'actual_level',v_chp.actual_level,
      'source',v_chp.source,
      'response_cards',v_active_count,
      'expected_cards',v_expected_count,
      'missing_loss',v_missing_loss,
      'wasted_loss',v_wasted_loss,
      'chp_loss',v_chp_loss,
      'missing_cards',v_missing_cards,
      'wasted_cards',v_wasted_cards
    ));
  end loop;

  v_round_loss:=least(30,v_round_loss);

  -- Only cards still placed at lock become a real expense.
  v_cash_used:=bcp_private.web_reserved_cash(p_room_id,v_room.current_round);
  if v_cash_used>v_room.cash_remaining then raise exception 'CASH_RESERVATION_EXCEEDS_BALANCE'; end if;
  v_cash_after:=v_room.cash_remaining-v_cash_used;
  update public.bcp_web_rooms
  set cash_remaining=v_cash_after,updated_at=now()
  where id=p_room_id returning * into v_room;

  select coalesce(jsonb_agg(jsonb_build_object(
    'site',x.site,
    'chp_code',x.chp_code,
    'cards_played',x.cards_played,
    'cash_spent',x.cash_spent
  ) order by x.site,x.chp_code),'[]'::jsonb)
  into v_extra_chps
  from (
    select
      p.site,
      a.chp_code,
      count(*)::integer as cards_played,
      sum(p.cash_cost)::bigint as cash_spent
    from public.bcp_web_placements p
    join bcp_private.action_master a on a.card_key=p.card_key
    where p.room_id=p_room_id
      and p.round_no=v_room.current_round
      and p.removed_at is null
      and not exists(
        select 1
        from bcp_private.scenario_chps s
        where s.scenario_set=v_room.scenario_set
          and s.round_no=v_room.current_round
          and s.site=p.site
          and s.chp_code=a.chp_code
          and (
            s.source='Base'
            or (v_room.twist_revealed and s.source in ('Twist','Base + Twist Upgrade'))
          )
      )
    group by p.site,a.chp_code
  ) x;

  v_bc_after:=greatest(0,v_room.business_continuity-v_round_loss);

  v_outcome:=case
    when v_bc_after<=0 then 'Business Continuity เหลือ 0 — ภารกิจล้มเหลว'
    when v_round_loss<=5 then 'ควบคุมสถานการณ์ได้ดี'
    when v_round_loss<=12 then 'ควบคุมได้ แต่มีช่องว่างในการตอบสนอง'
    when v_round_loss<=20 then 'สถานการณ์ได้รับผลกระทบอย่างมีนัยสำคัญ'
    else 'ความต่อเนื่องทางธุรกิจอยู่ภายใต้แรงกดดันสูง'
  end;

  insert into public.bcp_web_round_results(
    room_id,round_no,bc_loss,bc_after,cash_used_round,cash_after,outcome
  )
  values(
    p_room_id,v_room.current_round,v_round_loss,v_bc_after,
    v_cash_used,v_cash_after,v_outcome
  )
  returning * into v_result;

  v_details:=jsonb_build_object(
    'scenario_set',v_room.scenario_set,
    'round_no',v_room.current_round,
    'expected_chps',v_expected_details,
    'extra_chps',v_extra_chps,
    'level_selection_model','implicit_from_action_choice',
    'round_cap',30
  );

  insert into bcp_private.web_round_scoring_details(room_id,round_no,details)
  values(p_room_id,v_room.current_round,v_details)
  on conflict(room_id,round_no)
  do update set details=excluded.details;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'round_locked',p_actor_member_id,
    jsonb_build_object(
      'bc_loss',v_round_loss,
      'bc_after',v_bc_after,
      'cash_used',v_cash_used,
      'cash_after',v_cash_after,
      'outcome',v_outcome,
      'lock_mode',case when p_require_ready then 'team_ready' else 'timeout' end,
      'play_model','private_chp_decks'
    )
  );

  if v_room.current_round>=4 or v_bc_after<=0 or v_room.admin_force_finish_pending then
    update public.bcp_web_rooms
    set status='completed',
        completed_at=now(),
        admin_force_finish_pending=false,
        business_continuity=v_bc_after,
        round_started_at=null,
        round_ends_at=null,
        twist_reveal_at=null,
        updated_at=now()
    where id=p_room_id
    returning * into v_room;

    perform bcp_private.web_reset_ready(p_room_id);
  else
    v_next_round:=v_room.current_round+1;

    update public.bcp_web_rooms
    set current_round=v_next_round,
        business_continuity=v_bc_after,
        round_started_at=now(),
        round_ends_at=now()+make_interval(secs=>timer_seconds),
        twist_reveal_at=now()+make_interval(secs=>timer_seconds-twist_at_remaining),
        twist_revealed=false,
        updated_at=now()
    where id=p_room_id
    returning * into v_room;

    perform bcp_private.web_reset_ready(p_room_id);
    perform bcp_private.web_log_event(
      p_room_id,v_next_round,'round_started',p_actor_member_id,'{}'::jsonb
    );
  end if;

  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'result',jsonb_build_object(
      'round_no',v_result.round_no,
      'bc_loss',v_result.bc_loss,
      'bc_after',v_result.bc_after,
      'cash_used_round',v_result.cash_used_round,
      'cash_after',v_result.cash_after,
      'outcome',v_result.outcome,
      'locked_at',v_result.locked_at
    ),
    'room',jsonb_build_object(
      'status',v_room.status,
      'current_round',v_room.current_round,
      'business_continuity',v_room.business_continuity,
      'cash_remaining',v_room.cash_remaining,
      'twist_revealed',v_room.twist_revealed,
      'round_started_at',v_room.round_started_at,
      'round_ends_at',v_room.round_ends_at,
      'twist_reveal_at',v_room.twist_reveal_at
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION bcp_private.web_role_base(p_role text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    when p_role='CMC' or p_role in ('CMC_HO','CMC_PPD','CMC_NKL') then 'CMC'
    when p_role='CMD' or p_role in ('CMD_HO','CMD_PPD','CMD_NKL') then 'CMD'
    when p_role like 'CMT_%' then 'CMT'
    else null
  end
$function$;

CREATE OR REPLACE FUNCTION public.bcp_web_add_deck(p_room_id uuid, p_session_token text, p_site text, p_chp_code text, p_level smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_site text;
  v_deck public.bcp_web_decks;
  v_order integer;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  v_site:=bcp_private.web_role_site(v_member.role_key);
  if v_member.role_key not in ('CMC','CMD') and v_site is distinct from p_site then raise exception 'SITE_ROLE_REQUIRED'; end if;
  if p_site not in ('HO','PPD','NKL')
     or p_level is null or p_level not between 1 and 3
     or p_chp_code !~ '^CHP-([1-9]|1[0-4])$' then
    raise exception 'INVALID_DECK';
  end if;

  select coalesce(max(deck_order),0)+1 into v_order
  from public.bcp_web_decks
  where room_id=p_room_id and round_no=v_room.current_round and site=p_site;

  insert into public.bcp_web_decks(
    room_id,round_no,site,chp_code,selected_level,deck_order,created_by_member_id
  )
  values(
    p_room_id,v_room.current_round,p_site,p_chp_code,p_level,v_order,v_member.id
  )
  on conflict(room_id,round_no,site,chp_code) do update
    set selected_level=excluded.selected_level,updated_at=now()
  returning * into v_deck;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_set',v_member.id,
    jsonb_build_object('deck_id',v_deck.id,'site',p_site,'chp_code',p_chp_code,'level',p_level)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_deck.id,'site',v_deck.site,'chp_code',v_deck.chp_code,
    'selected_level',v_deck.selected_level,'deck_order',v_deck.deck_order
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_assign_role(p_room_id uuid, p_session_token text, p_member_id uuid, p_role_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare v_room public.bcp_web_rooms;v_member public.bcp_web_members;v_actor uuid;
begin
 if not bcp_private.web_is_admin(p_room_id,p_session_token) then raise exception 'ADMIN_REQUIRED';end if;
 if p_role_key is not null and p_role_key not in ('CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL')
 then raise exception 'INVALID_ROLE';end if;

 select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
 if v_room.id is null then raise exception 'ROOM_NOT_FOUND';end if;
 if v_room.status<>'lobby' then raise exception 'ROLE_ASSIGNMENT_LOCKED';end if;

 select * into v_member from public.bcp_web_members where id=p_member_id and room_id=p_room_id and left_at is null for update;
 if v_member.id is null then raise exception 'MEMBER_NOT_FOUND';end if;
 if p_role_key is null then
   update public.bcp_web_members
   set role_key=null,pending_role_key=null,role_accepted_at=null,ready_to_lock=false,updated_at=now()
   where id=v_member.id returning * into v_member;
 elsif v_member.role_key=p_role_key and v_member.pending_role_key is null then
   return jsonb_build_object('id',v_member.id,'role_key',v_member.role_key,'status','accepted','already',true);
 else
   -- Reassignment revokes any old accepted holder so only a confirmation gives the role.
   update public.bcp_web_members
   set role_key=null,role_accepted_at=null,ready_to_lock=false,updated_at=now()
   where room_id=p_room_id and role_key=p_role_key and left_at is null and id<>p_member_id;
   update public.bcp_web_members
   set pending_role_key=null,updated_at=now()
   where room_id=p_room_id and pending_role_key=p_role_key and left_at is null and id<>p_member_id;
   update public.bcp_web_members
   set role_key=case when is_bot then p_role_key else null end,
       pending_role_key=case when is_bot then null else p_role_key end,
       role_accepted_at=case when is_bot then now() else null end,
       ready_to_lock=false,updated_at=now()
   where id=v_member.id returning * into v_member;
 end if;
 v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
 perform bcp_private.web_log_event(p_room_id,null,'role_invited',v_actor,
   jsonb_build_object('member_id',v_member.id,'role_key',p_role_key,'accepted',v_member.role_key is not null));
 perform bcp_private.web_touch(p_room_id);
 return jsonb_build_object('id',v_member.id,'role_key',v_member.role_key,
   'pending_role_key',v_member.pending_role_key,
   'status',case when v_member.pending_role_key is not null then 'waiting_confirmation'
                 when v_member.role_key is not null then 'accepted' else 'cleared' end);
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_enable_solo_test(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_actor uuid;
  v_role text;
  v_token text;
  v_hash text;
  v_member public.bcp_web_members;
  v_sessions jsonb := '[]'::jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'lobby' then raise exception 'SOLO_TEST_ONLY_IN_LOBBY'; end if;

  if exists(
    select 1
    from public.bcp_web_members
    where room_id=p_room_id
      and (role_key is not null or pending_role_key is not null)
      and left_at is null
  ) then
    raise exception 'CLEAR_ROLE_ASSIGNMENTS_BEFORE_SOLO_TEST';
  end if;

  delete from public.bcp_web_members
  where room_id=p_room_id
    and is_bot
    and left_at is null;

  update public.bcp_web_rooms
  set is_test_mode=true,updated_at=now()
  where id=p_room_id;

  foreach v_role in array array[
    'CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL'
  ]
  loop
    v_token:=bcp_private.web_new_token();
    v_hash:=bcp_private.web_token_hash(v_token);

    insert into public.bcp_web_members(
      room_id,session_token_hash,display_name,role_key,is_admin,is_bot
    )
    values(
      p_room_id,
      v_hash,
      'Test · ' || v_role,
      v_role,
      false,
      true
    )
    returning * into v_member;

    v_sessions:=v_sessions || jsonb_build_array(
      jsonb_build_object(
        'member_id',v_member.id,
        'role_key',v_member.role_key,
        'display_name',v_member.display_name,
        'session_token',v_token
      )
    );
  end loop;

  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,null,'solo_test_enabled',v_actor,jsonb_build_object('roles',5)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'room_id',p_room_id,
    'is_test_mode',true,
    'sessions',v_sessions
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_get_state(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_base text;
  v_site text;
  v_story jsonb:='{}'::jsonb;
  v_hand jsonb:='[]'::jsonb;
  v_reserved_cash bigint:=0;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);

  if v_member.id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;

  update public.bcp_web_members
  set last_seen_at=now()
  where id=v_member.id;

  if v_room.status='playing' then
    v_reserved_cash:=bcp_private.web_reserved_cash(p_room_id,v_room.current_round);
  end if;

  if v_room.status in ('playing','completed')
     and v_room.scenario_set is not null
     and v_room.current_round>0 then
    v_base:=bcp_private.web_role_base(v_member.role_key);
    v_site:=bcp_private.web_role_site(v_member.role_key);

    select jsonb_strip_nulls(jsonb_build_object(
      'big_story',sr.big_story,
      'site_story',case
        when v_base<>'CMT' or v_site is null then null
        else bcp_private.web_sanitize_story(ss.base_story)
      end,
      'twist_active',v_room.twist_revealed,
      'twist_story',case
        when v_room.twist_revealed then sr.twist_story
        else null
      end,
      'site_twist_story',case
        when v_room.twist_revealed and v_base='CMT' and v_site is not null
        then bcp_private.web_sanitize_story(ss.twist_story)
        else null
      end
    ))
    into v_story
    from bcp_private.scenario_rounds sr
    left join bcp_private.scenario_sites ss
      on ss.scenario_set=sr.scenario_set
     and ss.round_no=sr.round_no
     and ss.site=v_site
    where sr.scenario_set=v_room.scenario_set
      and sr.round_no=v_room.current_round;

    if v_room.scenario_set=3 and v_room.current_round=3 and v_base='CMT' and v_site='PPD' then
      if exists (
        select 1 from public.bcp_web_placements p
        where p.room_id=p_room_id and p.round_no=2 and p.site='NKL'
          and p.card_key='Factory:CHP-2:12' and p.removed_at is null
      ) then
        v_story:=jsonb_set(v_story,'{site_story}',to_jsonb(coalesce(v_story->>'site_story','') || E'\n\n' ||
          'ผลต่อเนื่องจาก Round 2: เมื่อเปิดบันทึกการผลิตเดือนก่อน ฝ่ายคลังพระประแดงพบว่างานที่รับมาผลิตแทนนครหลวงทำให้วัตถุดิบกลุ่มเดียวกันถูกใช้เร็วกว่าที่ประเมินไว้ จึงเหลือรองรับแผนใหม่เพียงประมาณ 2 วัน'));
      else
        v_story:=jsonb_set(v_story,'{site_story}',to_jsonb(coalesce(v_story->>'site_story','') || E'\n\n' ||
          'ผลต่อเนื่องจาก Round 2: เมื่อเปิดยอดคำสั่งซื้อค้างส่ง ฝ่ายวางแผนพบว่านครหลวงยังมีสินค้าที่ผลิตไม่ทันจากช่วงขาดกำลังคน ส่วนพระประแดงใช้วัตถุดิบตามภาระงานเดิม แต่ทั้งสองโรงงานยังต้องเผชิญเรือวัตถุดิบล่าช้า'));
      end if;
    end if;
    if v_member.role_key is not null and v_room.status='playing' then
      select coalesce(jsonb_agg(jsonb_build_object(
        'card_key',a.card_key,
        'chp_code',a.chp_code,
        'title',a.action_title,
        'detail',a.detail,
        'role',a.owner_label,
        'cash_cost',a.cash_cost,
        'macro_id',m.macro_id,'macro_title',m.macro_title,'action_no',a.action_no,'eligible_levels',a.required_levels
      ) order by a.chp_code,a.action_no),'[]'::jsonb)
      into v_hand
      from bcp_private.action_master a
      left join bcp_private.web_macro_map_v2 m on m.card_key=a.card_key
      where (
        v_base=any(a.allowed_roles)
        or (v_base='CMT' and 'LRTs'=any(a.allowed_roles))
      )
      and (
        v_member.role_key in ('CMD','CMC')
        or a.site_type=(case when v_site='HO' then 'HO' else 'Factory' end)
      );
    end if;
  end if;

  return jsonb_build_object(
    'server_now',now(),
    'room',jsonb_build_object(
      'id',v_room.id,
      'code',v_room.code,
      'title',v_room.title,
      'status',v_room.status,
      'scenario_set',v_room.scenario_set,
      'current_round',v_room.current_round,
      'business_continuity',v_room.business_continuity,
      'starting_cash',v_room.starting_cash,
      'cash_remaining',v_room.cash_remaining,
      'cash_committed',v_room.cash_remaining,
      'cash_reserved',v_reserved_cash,
      'cash_available',v_room.cash_remaining-v_reserved_cash,
      'timer_seconds',v_room.timer_seconds,
      'twist_at_remaining',v_room.twist_at_remaining,
      'round_started_at',v_room.round_started_at,
      'round_ends_at',v_room.round_ends_at,
      'twist_reveal_at',v_room.twist_reveal_at,
      'twist_revealed',v_room.twist_revealed,
      'paused_at',v_room.paused_at,
      'pause_round_remaining_seconds',v_room.pause_round_remaining_seconds,
      'late_join_until',v_room.late_join_until,
      'completed_at',v_room.completed_at,
      'closed_at',v_room.closed_at,
      'close_reason',v_room.close_reason,
      'is_test_mode',v_room.is_test_mode,
      'revision',v_room.revision,'rules_version','basic-plan-macro-v2'
    ),
    'me',jsonb_build_object(
      'id',v_member.id,
      'display_name',v_member.display_name,
      'role_key',v_member.role_key,
      'pending_role_key',v_member.pending_role_key,
      'pending_guide',(select jsonb_build_object('title',g.title,'summary',g.summary,'points',g.sections,'source',g.source)
         from bcp_private.web_training_guides g
         where g.guide_key=split_part(v_member.pending_role_key,'_',1)),
      'is_admin',v_member.is_admin,
      'is_bot',v_member.is_bot,
      'ready_to_lock',v_member.ready_to_lock
    ),
    'story',v_story,
    'basic_plan',(
      select coalesce(jsonb_agg(jsonb_build_object('role_key',b.role_key,'crisis_level',b.crisis_level,'situation',b.situation,'proposed_response',b.proposed_response,'rationale',b.rationale,'twist_reviewed',b.twist_reviewed,'submitted_at',b.submitted_at) order by b.role_key),'[]'::jsonb)
      from bcp_private.web_basic_plan_records_v2 b where b.room_id=p_room_id and b.round_no=v_room.current_round
        and (v_member.is_admin or v_member.role_key in ('CMD','CMC') or (v_member.role_key is not null and (b.role_key in ('CMD','CMC') or b.role_key=v_member.role_key or bcp_private.web_role_site(b.role_key)=v_site)))
    ),
    'hand',v_hand,
    'members',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',m.id,
        'display_name',m.display_name,
        'role_key',m.role_key,
        'pending_role_key',case when v_member.is_admin then m.pending_role_key else null end,
        'role_accepted_at',case when v_member.is_admin then m.role_accepted_at else null end,
        'is_admin',m.is_admin,
        'is_bot',m.is_bot,
        'ready_to_lock',m.ready_to_lock,
        'joined_at',m.joined_at,
        'last_seen_at',m.last_seen_at,
        'online',case
          when m.is_bot then true
          else m.last_seen_at > now()-interval '45 seconds'
        end
      ) order by m.joined_at),'[]'::jsonb)
      from public.bcp_web_members m
      where m.room_id=p_room_id
        and m.left_at is null
    ),
    'decks',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',d.id,
        'room_id',d.room_id,
        'round_no',d.round_no,
        'site',d.site,
        'chp_code',d.chp_code,
        'selected_level',d.selected_level,
        'deck_order',d.deck_order,
        'created_by_member_id',d.created_by_member_id
      ) order by d.site,d.deck_order),'[]'::jsonb)
      from public.bcp_web_decks d
      where d.room_id=p_room_id
        and d.round_no=v_room.current_round
        and (v_site is null or d.site=v_site)
    ),
    'placements',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',p.id,
        'room_id',p.room_id,
        'round_no',p.round_no,
        'site',p.site,
        'deck_id',p.deck_id,
        'card_key',p.card_key,
        'placed_by_member_id',p.placed_by_member_id,
        'position',p.position,
        'cash_cost',p.cash_cost,
        'placed_at',p.placed_at,
        'chp_code',a.chp_code,
        'title',a.action_title,
        'detail',a.detail,
        'role',a.owner_label
      ) order by p.site,p.deck_id,p.position),'[]'::jsonb)
      from public.bcp_web_placements p
      join bcp_private.action_master a on a.card_key=p.card_key
      where p.room_id=p_room_id
        and p.round_no=v_room.current_round
        and p.removed_at is null
        and (v_site is null or p.site=v_site)
    ),
    'round_results',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',rr.round_no,
        'bc_loss',rr.bc_loss,
        'bc_after',rr.bc_after,
        'cash_used_round',rr.cash_used_round,
        'cash_after',rr.cash_after,
        'outcome',rr.outcome,
        'locked_at',rr.locked_at
      ) order by rr.round_no),'[]'::jsonb)
      from public.bcp_web_round_results rr
      where rr.room_id=p_room_id
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_play_action(p_room_id uuid, p_session_token text, p_deck_id uuid, p_card_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_deck public.bcp_web_decks;
  v_card bcp_private.action_master;
  v_base text;
  v_member_site text;
  v_existing public.bcp_web_placements;
  v_pos integer;
  v_placement public.bcp_web_placements;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select * into v_deck from public.bcp_web_decks
  where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round;
  if v_deck.id is null then raise exception 'DECK_NOT_FOUND'; end if;

  select * into v_card from bcp_private.action_master where card_key=p_card_key;
  if v_card.card_key is null then raise exception 'CARD_NOT_FOUND'; end if;
  if v_deck.chp_code is distinct from v_card.chp_code then raise exception 'CARD_CHP_MISMATCH'; end if;

  v_base:=bcp_private.web_role_base(v_member.role_key);
  v_member_site:=bcp_private.web_role_site(v_member.role_key);

  if not coalesce((
    v_base=any(v_card.allowed_roles)
    or (v_base='CMT' and 'LRTs'=any(v_card.allowed_roles))
  ),false) then
    raise exception 'CARD_NOT_OWNED_BY_ROLE';
  end if;

  if v_member.role_key not in ('CMD','CMC') and v_member_site is distinct from v_deck.site then raise exception 'WRONG_SITE'; end if;
  if v_card.site_type<>(case when v_deck.site='HO' then 'HO' else 'Factory' end) then
    raise exception 'CARD_SITE_TYPE_MISMATCH';
  end if;

  select * into v_existing
  from public.bcp_web_placements
  where room_id=p_room_id and round_no=v_room.current_round
    and site=v_deck.site and card_key=p_card_key
  limit 1;

  if v_existing.id is not null and v_existing.removed_at is null then
    raise exception 'CARD_ALREADY_USED';
  end if;

  select coalesce(max(position),0)+1 into v_pos
  from public.bcp_web_placements
  where deck_id=p_deck_id and removed_at is null;

  -- A placement reserves spendable cash; committed cash changes only when the round locks.
  if v_room.cash_remaining-bcp_private.web_reserved_cash(p_room_id,v_room.current_round)<v_card.cash_cost then
    raise exception 'INSUFFICIENT_CASH';
  end if;

  if v_existing.id is null then
    insert into public.bcp_web_placements(
      room_id,round_no,site,deck_id,card_key,placed_by_member_id,position,cash_cost
    )
    values(
      p_room_id,v_room.current_round,v_deck.site,p_deck_id,p_card_key,v_member.id,v_pos,v_card.cash_cost
    )
    returning * into v_placement;
  else
    update public.bcp_web_placements
    set deck_id=p_deck_id,placed_by_member_id=v_member.id,position=v_pos,
        removed_at=null,updated_at=now()
    where id=v_existing.id
    returning * into v_placement;
  end if;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'action_played',v_member.id,
    jsonb_build_object(
      'placement_id',v_placement.id,'deck_id',p_deck_id,'site',v_deck.site,
      'card_key',p_card_key,'cash_cost',v_card.cash_cost
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_placement.id,'deck_id',v_placement.deck_id,'card_key',v_placement.card_key,
    'site',v_placement.site,'position',v_placement.position,'cash_cost',v_placement.cash_cost
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_play_action_direct(p_room_id uuid, p_session_token text, p_site text, p_card_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_card bcp_private.action_master;
  v_base text;
  v_member_site text;
  v_expected_site_type text;
  v_deck public.bcp_web_decks;
  v_existing public.bcp_web_placements;
  v_pos integer;
  v_order integer;
  v_placement public.bcp_web_placements;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);

  if v_member.id is null or v_member.role_key is null then
    raise exception 'ROLE_REQUIRED';
  end if;

  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;
  if v_room.paused_at is not null then
    raise exception 'GAME_PAUSED';
  end if;
  if p_site is null or p_site not in ('HO','PPD','NKL') then
    raise exception 'INVALID_SITE';
  end if;

  select * into v_card
  from bcp_private.action_master
  where card_key=p_card_key;

  if v_card.card_key is null then
    raise exception 'CARD_NOT_FOUND';
  end if;

  v_base:=bcp_private.web_role_base(v_member.role_key);
  v_member_site:=bcp_private.web_role_site(v_member.role_key);
  v_expected_site_type:=case when p_site='HO' then 'HO' else 'Factory' end;

  if not coalesce((
    v_base=any(v_card.allowed_roles)
    or (v_base='CMT' and 'LRTs'=any(v_card.allowed_roles))
  ),false) then
    raise exception 'CARD_NOT_OWNED_BY_ROLE';
  end if;

  if v_member.role_key not in ('CMD','CMC') and v_member_site is distinct from p_site then
    raise exception 'WRONG_SITE';
  end if;

  if v_card.site_type<>v_expected_site_type then
    raise exception 'CARD_SITE_TYPE_MISMATCH';
  end if;

  select * into v_existing
  from public.bcp_web_placements
  where room_id=p_room_id
    and round_no=v_room.current_round
    and site=p_site
    and card_key=p_card_key
  limit 1;

  if v_existing.id is not null and v_existing.removed_at is null then
    raise exception 'CARD_ALREADY_USED';
  end if;

  select * into v_deck
  from public.bcp_web_decks
  where room_id=p_room_id
    and round_no=v_room.current_round
    and site=p_site
    and chp_code=v_card.chp_code
  limit 1
  for update;

  if v_deck.id is null then
    select coalesce(max(deck_order),0)+1 into v_order
    from public.bcp_web_decks
    where room_id=p_room_id
      and round_no=v_room.current_round
      and site=p_site;

    insert into public.bcp_web_decks(
      room_id,round_no,site,chp_code,selected_level,deck_order,created_by_member_id
    )
    values(
      p_room_id,v_room.current_round,p_site,v_card.chp_code,null,v_order,v_member.id
    )
    returning * into v_deck;
  end if;

  select coalesce(max(position),0)+1 into v_pos
  from public.bcp_web_placements
  where deck_id=v_deck.id
    and removed_at is null;

  -- A placement reserves spendable cash; committed cash changes only when the round locks.
  if v_room.cash_remaining-bcp_private.web_reserved_cash(p_room_id,v_room.current_round)<v_card.cash_cost then
    raise exception 'INSUFFICIENT_CASH';
  end if;

  if v_existing.id is null then
    insert into public.bcp_web_placements(
      room_id,round_no,site,deck_id,card_key,placed_by_member_id,position,cash_cost
    )
    values(
      p_room_id,v_room.current_round,p_site,v_deck.id,p_card_key,v_member.id,v_pos,v_card.cash_cost
    )
    returning * into v_placement;
  else
    update public.bcp_web_placements
    set deck_id=v_deck.id,
        placed_by_member_id=v_member.id,
        position=v_pos,
        removed_at=null,
        updated_at=now()
    where id=v_existing.id
    returning * into v_placement;
  end if;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'action_played',v_member.id,
    jsonb_build_object(
      'placement_id',v_placement.id,
      'site',p_site,
      'chp_code',v_card.chp_code,
      'card_key',p_card_key,
      'cash_cost',v_card.cash_cost,
      'play_model','private_chp_deck_direct'
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_placement.id,
    'deck_id',v_placement.deck_id,
    'card_key',v_placement.card_key,
    'site',v_placement.site,
    'chp_code',v_card.chp_code,
    'position',v_placement.position,
    'cash_cost',v_placement.cash_cost
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_reassign_role(p_room_id uuid, p_session_token text, p_member_id uuid, p_role_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_target public.bcp_web_members;
  v_holder public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_actor uuid;
  v_transferred integer:=0;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_role_key not in ('CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL') then
    raise exception 'INVALID_ROLE';
  end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;

  select * into v_target
  from public.bcp_web_members
  where id=p_member_id and room_id=p_room_id and left_at is null
  for update;

  if v_target.id is null then raise exception 'MEMBER_NOT_FOUND'; end if;
  if v_target.is_bot then raise exception 'BOT_ROLE_RECOVERY_NOT_ALLOWED'; end if;
  if v_target.role_key is not null and v_target.role_key<>p_role_key then
    raise exception 'TARGET_ALREADY_HAS_ROLE';
  end if;

  select * into v_holder
  from public.bcp_web_members
  where room_id=p_room_id and role_key=p_role_key and left_at is null
  limit 1
  for update;

  if v_holder.id is not null
     and v_holder.id<>v_target.id
     and v_holder.last_seen_at > now()-interval '90 seconds'
     and not v_holder.is_bot then
    raise exception 'ROLE_HOLDER_STILL_ONLINE';
  end if;

  if v_holder.id is not null and v_holder.id<>v_target.id then
    update public.bcp_web_placements
    set placed_by_member_id=v_target.id,updated_at=now()
    where room_id=p_room_id
      and round_no=v_room.current_round
      and placed_by_member_id=v_holder.id
      and removed_at is null;
    get diagnostics v_transferred = row_count;

    update public.bcp_web_members
    set role_key=null,ready_to_lock=false,updated_at=now()
    where id=v_holder.id;
  end if;

  update public.bcp_web_members
  set role_key=p_role_key,ready_to_lock=false,last_seen_at=now(),updated_at=now()
  where id=v_target.id
  returning * into v_target;

  perform bcp_private.web_reset_ready(p_room_id);
  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'role_reassigned',v_actor,
    jsonb_build_object(
      'role_key',p_role_key,
      'new_member_id',v_target.id,
      'old_member_id',v_holder.id,
      'active_cards_transferred',v_transferred
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_target.id,'display_name',v_target.display_name,'role_key',v_target.role_key,
    'active_cards_transferred',v_transferred
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_remove_deck(p_room_id uuid, p_session_token text, p_deck_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_deck public.bcp_web_decks;
  v_site text;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select * into v_deck from public.bcp_web_decks
  where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round;
  if v_deck.id is null then raise exception 'DECK_NOT_FOUND'; end if;

  v_site:=bcp_private.web_role_site(v_member.role_key);
  if not coalesce(v_member.is_admin,false) and coalesce(v_member.role_key,'') not in ('CMD','CMC') and v_site is distinct from v_deck.site then
    raise exception 'SITE_ROLE_REQUIRED';
  end if;

  if exists(
    select 1 from public.bcp_web_placements
    where deck_id=p_deck_id and removed_at is null
  ) then
    raise exception 'DECK_HAS_ACTIVE_CARDS';
  end if;

  delete from public.bcp_web_decks where id=p_deck_id;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_removed',v_member.id,
    jsonb_build_object('deck_id',p_deck_id,'site',v_deck.site,'chp_code',v_deck.chp_code)
  );
  perform bcp_private.web_touch(p_room_id);
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_reorder_deck(p_room_id uuid, p_session_token text, p_deck_id uuid, p_placement_ids uuid[])
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_expected integer;
  v_given integer;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  if not exists(
    select 1 from public.bcp_web_decks
    where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round
  ) then raise exception 'DECK_NOT_FOUND'; end if;

  -- Only an assigned Site's CMD/CMT may reorder that Site's Actions.
  -- CMC is the team-wide coordinator and may reorder any Site.
  if v_member.role_key not in ('CMD','CMC') and not exists (
    select 1 from public.bcp_web_decks d
    where d.id=p_deck_id and d.site=bcp_private.web_role_site(v_member.role_key)
  ) then raise exception 'SITE_ROLE_REQUIRED'; end if;

  select count(*) into v_expected
  from public.bcp_web_placements
  where deck_id=p_deck_id and removed_at is null;

  select count(distinct x) into v_given
  from unnest(coalesce(p_placement_ids,'{}'::uuid[])) x;

  if v_expected<>v_given or v_expected<>coalesce(cardinality(p_placement_ids),0) or exists(
    select 1
    from unnest(coalesce(p_placement_ids,'{}'::uuid[])) x
    where not exists(
      select 1 from public.bcp_web_placements p
      where p.id=x and p.deck_id=p_deck_id and p.removed_at is null
    )
  ) then
    raise exception 'ORDER_MUST_INCLUDE_ALL_ACTIVE_CARDS_ONCE';
  end if;

  with ord as (
    select x as id,ordinality::int as pos
    from unnest(coalesce(p_placement_ids,'{}'::uuid[]))
         with ordinality as u(x,ordinality)
  )
  update public.bcp_web_placements p
  set position=ord.pos,updated_at=now()
  from ord
  where p.id=ord.id;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_reordered',v_member.id,
    jsonb_build_object('deck_id',p_deck_id,'placement_ids',to_jsonb(p_placement_ids))
  );
  perform bcp_private.web_touch(p_room_id);
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_set_ready(p_room_id uuid, p_session_token text, p_ready boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_ready_count integer;
  v_role_count integer;
  v_has_twist boolean;
  v_auto_locked jsonb:=null;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  if coalesce(p_ready,false) and not exists (select 1 from bcp_private.web_basic_plan_records_v2 b where b.room_id=p_room_id and b.round_no=v_room.current_round and b.role_key=v_member.role_key and b.member_id=v_member.id and b.twist_reviewed=v_room.twist_revealed) then raise exception 'BASIC_PLAN_RECORD_REQUIRED'; end if;

  update public.bcp_web_members
  set ready_to_lock=coalesce(p_ready,false),updated_at=now()
  where id=v_member.id
  returning * into v_member;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,
    case when p_ready then 'player_ready' else 'player_unready' end,
    v_member.id,jsonb_build_object('role_key',v_member.role_key)
  );
  -- Room row is locked above: concurrent Ready requests serialize here.
  -- The fifth Ready advances on the SERVER in the same transaction.
  select count(*) filter(where role_key is not null),
         count(*) filter(where role_key is not null and ready_to_lock)
    into v_role_count,v_ready_count
    from public.bcp_web_members where room_id=p_room_id and left_at is null;
  if p_ready and v_role_count=5 and v_ready_count=5 then
    select coalesce(nullif(btrim(twist_story),''),'')<>''
      into v_has_twist from bcp_private.scenario_rounds
      where scenario_set=v_room.scenario_set and round_no=v_room.current_round;
    if not coalesce(v_has_twist,false) or v_room.twist_revealed
      or (v_room.scenario_set=3 and v_room.current_round=3) then
      v_auto_locked:=bcp_private.web_lock_round_internal(p_room_id,v_member.id,true);
    end if;
  end if;
  if v_auto_locked is null then perform bcp_private.web_touch(p_room_id); end if;
  return jsonb_build_object(
    'id',v_member.id,'role_key',v_member.role_key,'ready_to_lock',v_member.ready_to_lock,
    'ready_count',v_ready_count,'role_count',v_role_count,
    'round_locked',v_auto_locked is not null,
    'locked_round',case when v_auto_locked is not null then v_room.current_round else null end,
    'waiting_for_twist',p_ready and v_ready_count=5 and coalesce(v_has_twist,false)
      and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3)
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_start_game(p_room_id uuid, p_session_token text, p_scenario_set smallint, p_starting_cash bigint, p_timer_seconds integer DEFAULT 900, p_twist_at_remaining integer DEFAULT 360)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_roles integer;
  v_available_roles integer;
  v_actor uuid;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then raise exception 'ADMIN_REQUIRED'; end if;
  if p_scenario_set is null or p_scenario_set not in (1,2,3) then raise exception 'INVALID_SCENARIO_SET'; end if;
  if p_starting_cash is null or p_starting_cash<=0 then raise exception 'INVALID_STARTING_CASH'; end if;
  if p_timer_seconds is null or p_timer_seconds not between 60 and 3600 then raise exception 'INVALID_TIMER'; end if;
  if p_twist_at_remaining is null or p_twist_at_remaining<0 or p_twist_at_remaining>1800 or p_twist_at_remaining>=p_timer_seconds then raise exception 'INVALID_TWIST_TIMING'; end if;

  select count(*) into v_roles
  from public.bcp_web_members
  where room_id=p_room_id
    and role_key is not null
    and left_at is null;

  if v_roles<>5 or exists (select 1 from public.bcp_web_members where room_id=p_room_id and left_at is null and role_key is not null and role_key not in ('CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL')) then raise exception 'ALL_5_ROLES_REQUIRED'; end if;

  select count(*) into v_available_roles
  from public.bcp_web_members
  where room_id=p_room_id
    and role_key is not null
    and left_at is null
    and (is_bot or last_seen_at > now()-interval '90 seconds');

  if v_available_roles<>5 then raise exception 'ALL_5_ROLES_MUST_BE_ONLINE'; end if;

  update public.bcp_web_rooms
  set status='playing',
      scenario_set=p_scenario_set,
      current_round=1,
      business_continuity=100,
      starting_cash=p_starting_cash,
      cash_remaining=p_starting_cash,
      timer_seconds=p_timer_seconds,
      twist_at_remaining=p_twist_at_remaining,
      round_started_at=now(),
      round_ends_at=now()+make_interval(secs=>p_timer_seconds),
      twist_reveal_at=now()+make_interval(secs=>p_timer_seconds-p_twist_at_remaining),
      twist_revealed=false,
      late_join_until=null,
      paused_at=null,
      pause_round_remaining_seconds=null,
      pause_twist_remaining_seconds=null,
      updated_at=now()
  where id=p_room_id and status='lobby'
  returning * into v_room;

  if v_room.id is null then raise exception 'ROOM_NOT_IN_LOBBY'; end if;

  perform bcp_private.web_reset_ready(p_room_id);
  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,1::smallint,'game_started',v_actor,
    jsonb_build_object(
      'scenario_set',p_scenario_set,
      'starting_cash',p_starting_cash,
      'timer_seconds',p_timer_seconds,
      'twist_at_remaining',p_twist_at_remaining
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_room.id,'code',v_room.code,'status',v_room.status,
    'scenario_set',v_room.scenario_set,'current_round',v_room.current_round,
    'business_continuity',v_room.business_continuity,
    'starting_cash',v_room.starting_cash,'cash_remaining',v_room.cash_remaining,
    'timer_seconds',v_room.timer_seconds,'twist_at_remaining',v_room.twist_at_remaining,
    'round_started_at',v_room.round_started_at,'round_ends_at',v_room.round_ends_at,
    'twist_reveal_at',v_room.twist_reveal_at,'twist_revealed',v_room.twist_revealed
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_record_basic_plan_v2(p_room_id uuid,p_session_token text,p_round_no smallint,p_crisis_level smallint,p_situation text,p_proposed_response text,p_rationale text,p_twist_reviewed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public','bcp_private' AS $bp$
DECLARE v_member public.bcp_web_members; v_room public.bcp_web_rooms;
BEGIN
 SELECT * INTO v_room FROM public.bcp_web_rooms WHERE id=p_room_id FOR UPDATE;
 IF v_room.id IS NULL OR v_room.status<>'playing' THEN RAISE EXCEPTION 'GAME_NOT_PLAYING'; END IF;
 IF v_room.paused_at IS NOT NULL THEN RAISE EXCEPTION 'GAME_PAUSED'; END IF;
 IF p_round_no IS DISTINCT FROM v_room.current_round OR p_twist_reviewed IS DISTINCT FROM v_room.twist_revealed THEN RAISE EXCEPTION 'STALE_DECISION_CONTEXT'; END IF;
 SELECT * INTO v_member FROM public.bcp_web_members WHERE id=bcp_private.web_member_id(p_room_id,p_session_token) AND left_at IS NULL;
 IF v_member.id IS NULL OR COALESCE(v_member.role_key,'') NOT IN ('CMD','CMC','CMT_HO','CMT_PPD','CMT_NKL') THEN RAISE EXCEPTION 'ROLE_REQUIRED'; END IF;
 IF (p_crisis_level IS NOT NULL AND p_crisis_level NOT BETWEEN 1 AND 3) OR char_length(btrim(coalesce(p_situation,''))) NOT BETWEEN 1 AND 1200 OR char_length(btrim(coalesce(p_proposed_response,''))) NOT BETWEEN 1 AND 1200 OR char_length(btrim(coalesce(p_rationale,''))) NOT BETWEEN 1 AND 1200 THEN
  RAISE EXCEPTION 'INVALID_BASIC_PLAN_RECORD';
 END IF;
 INSERT INTO bcp_private.web_basic_plan_records_v2(room_id,round_no,role_key,member_id,crisis_level,situation,proposed_response,rationale,twist_reviewed)
 VALUES(p_room_id,p_round_no,v_member.role_key,v_member.id,p_crisis_level,btrim(p_situation),btrim(p_proposed_response),btrim(p_rationale),p_twist_reviewed)
 ON CONFLICT(room_id,round_no,role_key) DO UPDATE SET member_id=excluded.member_id,crisis_level=excluded.crisis_level,situation=excluded.situation,proposed_response=excluded.proposed_response,rationale=excluded.rationale,twist_reviewed=excluded.twist_reviewed,submitted_at=now();
 PERFORM bcp_private.web_reset_ready(p_room_id);
 -- Keep participant text in the access-controlled record table, not a public realtime signal.
 PERFORM bcp_private.web_log_event(p_room_id,p_round_no,'basic_plan_recorded',v_member.id,jsonb_build_object('role_key',v_member.role_key,'twist_reviewed',p_twist_reviewed));
 PERFORM bcp_private.web_touch(p_room_id);
 RETURN jsonb_build_object('saved',true,'round_no',p_round_no,'role_key',v_member.role_key);
END $bp$;
REVOKE ALL ON FUNCTION public.bcp_web_record_basic_plan_v2(uuid,text,smallint,smallint,text,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bcp_web_record_basic_plan_v2(uuid,text,smallint,smallint,text,text,text,boolean) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.bcp_web_play_macro_v2(p_room_id uuid, p_session_token text, p_site text, p_macro_id text, p_card_keys text[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public','bcp_private' AS $macro$
DECLARE v_key text; v_items jsonb:='[]'::jsonb; v_count int; v_room public.bcp_web_rooms;
BEGIN
 IF bcp_private.web_member_id(p_room_id,p_session_token) IS NULL THEN RAISE EXCEPTION 'MEMBER_REQUIRED'; END IF;
 SELECT * INTO v_room FROM public.bcp_web_rooms WHERE id=p_room_id FOR UPDATE;
 IF v_room.id IS NULL OR v_room.status<>'playing' THEN RAISE EXCEPTION 'GAME_NOT_PLAYING'; END IF;
 IF v_room.paused_at IS NOT NULL THEN RAISE EXCEPTION 'GAME_PAUSED'; END IF;
 IF p_site IS NULL OR p_site NOT IN ('HO','PPD','NKL') THEN RAISE EXCEPTION 'INVALID_SITE'; END IF;
 IF coalesce(cardinality(p_card_keys),0) NOT BETWEEN 1 AND 10 OR p_macro_id IS NULL THEN RAISE EXCEPTION 'INVALID_MACRO_SELECTION'; END IF;
 SELECT count(DISTINCT k) INTO v_count FROM unnest(p_card_keys) AS u(k);
 IF v_count<>cardinality(p_card_keys) OR EXISTS (
  SELECT 1 FROM unnest(p_card_keys) u(k) WHERE NOT EXISTS (
    SELECT 1 FROM bcp_private.web_macro_map_v2 m WHERE m.card_key=u.k AND m.macro_id=p_macro_id
  )
 ) THEN RAISE EXCEPTION 'INVALID_MACRO_SELECTION'; END IF;
 -- Calls are atomic in the same transaction; no implicit child selection or cash discount.
 FOREACH v_key IN ARRAY p_card_keys LOOP
  v_items:=v_items || jsonb_build_array(public.bcp_web_play_action_direct(p_room_id,p_session_token,p_site,v_key));
 END LOOP;
 RETURN jsonb_build_object('macro_id',p_macro_id,'site',p_site,'placements',v_items,'count',v_count);
END $macro$;
REVOKE ALL ON FUNCTION public.bcp_web_play_macro_v2(uuid,text,text,text,text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bcp_web_play_macro_v2(uuid,text,text,text,text[]) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.bcp_web_rules_version() RETURNS text
LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $version$ SELECT 'basic-plan-macro-v2'::text $version$;
REVOKE ALL ON FUNCTION public.bcp_web_rules_version() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bcp_web_rules_version() TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.bcp_web_get_debrief(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member_id uuid;
  v_room public.bcp_web_rooms;
begin
  v_member_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member_id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'completed' then raise exception 'DEBRIEF_AVAILABLE_AFTER_ROUND_4'; end if;

  return jsonb_build_object(
    'room',jsonb_build_object(
      'id',v_room.id,'code',v_room.code,'title',v_room.title,
      'business_continuity',v_room.business_continuity,
      'starting_cash',v_room.starting_cash,'cash_remaining',v_room.cash_remaining
    ),
    'rounds',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',rr.round_no,
        'summary',jsonb_build_object(
          'bc_loss',rr.bc_loss,'bc_after',rr.bc_after,
          'cash_used_round',rr.cash_used_round,'cash_after',rr.cash_after,
          'outcome',rr.outcome,'locked_at',rr.locked_at
        ),
        'scoring',sd.details
      ) order by rr.round_no),'[]'::jsonb)
      from public.bcp_web_round_results rr
      left join bcp_private.web_round_scoring_details sd
        on sd.room_id=rr.room_id and sd.round_no=rr.round_no
      where rr.room_id=p_room_id
    ),
    'basic_plan_records',(
      select coalesce(jsonb_agg(jsonb_build_object('round_no',b.round_no,'role_key',b.role_key,'crisis_level',b.crisis_level,'situation',b.situation,'proposed_response',b.proposed_response,'rationale',b.rationale,'twist_reviewed',b.twist_reviewed,'submitted_at',b.submitted_at) order by b.round_no,b.role_key),'[]'::jsonb)
      from bcp_private.web_basic_plan_records_v2 b where b.room_id=p_room_id
    ),
    'answer_key',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',sa.round_no,'site',sa.site,'chp_code',sa.chp_code,
        'level',sa.actual_level,'source',case when v_room.scenario_set=3 and sa.round_no=3 and sa.site='PPD' and sa.source='Twist' then 'Base' else sa.source end,'seq',sa.seq,
        'card_key',sa.card_key,'title',am.action_title,'detail',am.detail,
        'role',am.owner_label,'cash_cost',am.cash_cost,'bc_loss',sa.bc_loss
      ) order by sa.round_no,sa.site,sa.chp_code,sa.seq),'[]'::jsonb)
      from bcp_private.scenario_actions sa
      join bcp_private.action_master am on am.card_key=sa.card_key
      where sa.scenario_set=v_room.scenario_set and sa.round_no<=v_room.current_round
        and (
          v_room.scenario_set<>3 or sa.round_no<>3 or sa.source<>'Twist'
          or exists (
            select 1
            from bcp_private.web_round_scoring_details d,
                 lateral jsonb_array_elements(d.details->'expected_chps') ec
            where d.room_id=p_room_id and d.round_no=3
              and ec->>'site'=sa.site and ec->>'chp_code'=sa.chp_code
              and (ec->>'expected_cards')::int >= case when sa.site='PPD' then 3 else 1 end
          )
        )
    ),
    'card_catalog',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'card_key',a.card_key,'title',a.action_title,'chp_code',a.chp_code,
        'role',a.owner_label,'cash_cost',a.cash_cost,'site_type',a.site_type
      ) order by a.chp_code,a.action_no),'[]'::jsonb)
      from bcp_private.action_master a
    ),
    'members',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',m.id,'display_name',m.display_name,'role_key',m.role_key,'is_bot',m.is_bot
      ) order by m.joined_at),'[]'::jsonb)
      from public.bcp_web_members m where m.room_id=p_room_id
    ),
    'replay',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',e.id,'round_no',e.round_no,'event_type',e.event_type,
        'actor_member_id',e.actor_member_id,'payload',e.payload,'created_at',e.created_at
      ) order by e.created_at),'[]'::jsonb)
      from public.bcp_web_events e where e.room_id=p_room_id
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_admin_override(p_room_id uuid, p_session_token text, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_admin uuid;
  v_has_twist boolean;
  v_role_count int;
  v_ready_before int;
  v_revealed boolean:=false;
  v_finish boolean;
  v_score jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_action not in ('reveal_twist','end_round','finish_game') then
    raise exception 'INVALID_ADMIN_ACTION';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;
  v_admin:=bcp_private.web_member_id(p_room_id,p_session_token);

  select coalesce(btrim(twist_story),'')<>'' into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;

  if p_action='reveal_twist' then
    if not coalesce(v_has_twist,false) then
      return jsonb_build_object('revealed',false,'reason','NO_TWIST_THIS_ROUND');
    end if;
    if v_room.twist_revealed then
      return jsonb_build_object('revealed',true,'already',true);
    end if;
    update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
    where id=p_room_id;
    perform bcp_private.web_reset_ready(p_room_id);
    perform bcp_private.web_log_event(
      p_room_id,v_room.current_round,'twist_revealed',v_admin,
      jsonb_build_object('admin_override',true,'manual_early_reveal',true)
    );
    perform bcp_private.web_touch(p_room_id);
    return jsonb_build_object('revealed',true,'admin_override',true,'round_no',v_room.current_round);
  end if;

  select count(*),count(*) filter (where ready_to_lock)
  into v_role_count,v_ready_before
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>5 then raise exception 'ALL_5_ROLES_REQUIRED'; end if;

  if coalesce(v_has_twist,false) and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3) then
    update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
    where id=p_room_id;
    v_revealed:=true;
    perform bcp_private.web_log_event(
      p_room_id,v_room.current_round,'twist_revealed',v_admin,
      jsonb_build_object('admin_override',true,'auto_reveal_before_lock',true)
    );
  end if;

  v_finish:=(p_action='finish_game');
  update public.bcp_web_rooms set
    admin_force_finish_pending=v_finish,
    paused_at=null,
    pause_round_remaining_seconds=null,
    pause_twist_remaining_seconds=null,
    updated_at=now()
  where id=p_room_id;

  update public.bcp_web_members
  set ready_to_lock=true,updated_at=now()
  where room_id=p_room_id and role_key is not null and left_at is null;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'admin_override',v_admin,
    jsonb_build_object('action',p_action,'ready_before',v_ready_before,
      'ready_after',5,'twist_auto_revealed',v_revealed,'was_paused',v_room.paused_at is not null)
  );
  v_score:=bcp_private.web_lock_round_internal(p_room_id,v_admin,true);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'admin_override_completed',v_admin,
    jsonb_build_object('action',p_action,'round_no',v_room.current_round,
      'final_status',v_score->'room'->>'status')
  );
  return jsonb_build_object('all_ready',true,'ready_roles',5,
    'ready_before',v_ready_before,'locked_round',v_room.current_round,
    'twist_auto_revealed',v_revealed,'force_finished',v_finish,'result',v_score);
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_solo_all_ready_and_lock(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_admin_id uuid;
  v_role_count integer;
  v_bot_count integer;
  v_updated integer;
  v_has_twist boolean;
  v_result jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if not coalesce(v_room.is_test_mode,false) then raise exception 'SOLO_TEST_ONLY'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select count(*),count(*) filter (where is_bot and left_at is null)
  into v_role_count,v_bot_count
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>5 or v_bot_count<>5 then raise exception 'SOLO_TEST_5_VIRTUAL_ROLES_REQUIRED'; end if;

  select coalesce(btrim(twist_story),'')<>'' into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;
  if coalesce(v_has_twist,false) and not v_room.twist_revealed then
    raise exception 'SOLO_REVEAL_TWIST_FIRST';
  end if;

  update public.bcp_web_members
  set ready_to_lock=true,updated_at=now()
  where room_id=p_room_id and role_key is not null and is_bot and left_at is null;
  get diagnostics v_updated=row_count;
  if v_updated<>5 then raise exception 'SOLO_TEST_5_VIRTUAL_ROLES_REQUIRED'; end if;

  v_admin_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'solo_all_ready',v_admin_id,
    jsonb_build_object('ready_roles',5,'mode','solo_test')
  );

  -- Calls the existing authoritative scorer with its full Ready/Twist guards.
  v_result:=bcp_private.web_lock_round_internal(p_room_id,v_admin_id,true);

  return jsonb_build_object(
    'all_ready',true,
    'ready_roles',5,
    'locked_round',v_room.current_round,
    'result',v_result
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_solo_reveal_twist_now(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_member_id uuid;
  v_twist_exists boolean;
  v_bot_count integer;
  v_role_count integer;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if not coalesce(v_room.is_test_mode,false) then raise exception 'SOLO_TEST_ONLY'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select count(*),count(*) filter (where is_bot and left_at is null)
  into v_role_count,v_bot_count
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>5 or v_bot_count<>5 then raise exception 'SOLO_TEST_5_VIRTUAL_ROLES_REQUIRED'; end if;

  select coalesce(btrim(twist_story),'')<>'' into v_twist_exists
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;

  if not coalesce(v_twist_exists,false) then
    return jsonb_build_object('revealed',false,'reason','NO_TWIST_THIS_ROUND');
  end if;

  if v_room.twist_revealed then
    return jsonb_build_object('revealed',true,'already',true);
  end if;

  update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
  where id=p_room_id;

  perform bcp_private.web_reset_ready(p_room_id);
  v_member_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'twist_revealed',v_member_id,
    jsonb_build_object('manual_solo_reveal',true)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object('revealed',true,'round_no',v_room.current_round,'manual_solo_reveal',true);
end $function$;

COMMIT;
