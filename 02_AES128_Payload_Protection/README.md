# 02_AES128_Payload_Protection

وحدة تشفير **AES-128** متكاملة بلغة Verilog (RTL) مصممة للعمل على FPGA وفق معيار **NIST FIPS 197**، مع توليد مفاتيح فوري (**On-the-Fly Key Expansion**) وزمن تنفيذ ثابت يبلغ **11 Clock Cycles**.

## المعمارية الداخلية (Datapath & FSM)

* **Datapath:**
  * **Data Loop:** سجل حالة `state_reg` بعرض 128-bit ينفذ العمليات التوافقية لكل لفة: `SubBytes` (عبر 16 نسخة من `aes128_sbox`)، ثم `ShiftRows`، ثم `MixColumns` (يُلغى في اللفة العاشرة والأخيرة عبر `is_last_round`)، ثم `AddRoundKey`.
  * **Key Expansion:** توليد مفاتيح اللفات لحظياً عبر `aes128_key_expand` باستخدام 4 نسخ من `S-Box` وجدول `Rcon` لللفات من 1 إلى 10.
* **FSM والزمن (11 Clock Cycles):**
  * `S_IDLE`: انتظار إشارة `start`؛ عند تفعيلها (Cycle 0) يتم تسجيل `block_in ^ key_in` ورفع `busy = 1` والانتقال إلى `S_BUSY`.
  * `S_BUSY`: تنفيذ اللفات من 1 إلى 9 عبر العداد `round_cnt` وتحديث `state_reg` و`key_reg` في كل نبضة ساعة. إذا جاءت `start` أثناء الانشغال يتم رفع إشارة الخطأ `err` لنبضة واحدة دون إفساد العملية الجارية.
  * `S_LAST_ROUND`: تنفيذ اللفة 10 (بدون `MixColumns`) في النبضة رقم 10 (الحادية عشرة منذ بدء العملية)، وإخراج `block_out` ورفع `done = 1` وإنزال `busy = 0`، مع دعم قبول بلوك جديد فوراً (`Back-to-Back`) إذا كانت `start` مفعّلة في نفس اللحظة.

## هيكل المجلدات

* `rtl/`: `aes128_sbox.v`، `aes128_key_expand.v`، `aes128_round.v`، `aes128_core.v`
* `tb/`: `tb_aes128_core.v`
* `sim/`: `aes128_golden.py`
* `docs/`: ملفات التوثيق، ومخطط التصميم `diagram.svg`، وملاحظات التشغيل

## خطوات المحاكاة والتشغيل

1. أضف ملفات `rtl/*.v` كـ Design Sources وملف `tb/tb_aes128_core.v` كـ Simulation Source في Vivado أو ModelSim.
2. شغّل Behavioral Simulation وتابع مخرجات وحدة التحكم للتأكد من اجتياز جميع اختبارات القبول.
3. يمكنك تشغيل `python sim/aes128_golden.py` لمراجعة تتبع كل لفة على متجه NIST FIPS 197 Appendix B.