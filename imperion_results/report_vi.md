# Imperion Gold — Báo cáo kiểm định và chuẩn bị backtest

**Ngày lập:** 23/12/2026

**Đối tượng yêu cầu:** `Imperion Gold.ex5`, XAUUSD M30, dữ liệu `XAUUSD_M1.csv.gz`

**Trạng thái:** **CHƯA CHẠY ĐƯỢC BACKTEST EX5 TRONG MT5.**

> Đây là báo cáo kiểm định toàn bộ dữ liệu và đọc tĩnh mã `Imperion Gold.mq5` đi kèm, không phải kết quả giao dịch của EX5. Môi trường Linux hiện tại không có MT5 Strategy Tester, MetaTester, terminal64.exe hoặc Wine trong PATH; thư mục /opt cũng không có bản cài MT5. Không có lần thực thi EA native nào trong phiên này. Không tạo lệnh giao dịch, equity curve hay lợi nhuận giả lập để thay thế kết quả còn thiếu.

## 1. Kết luận điều hành

1. Dữ liệu có **1.083.283 nến M1**, từ **30/11/2023 17:00** đến **18/12/2026 21:57**, theo timestamp trong tệp. Không có trường rỗng, timestamp trùng, thứ tự thời gian ngược hoặc OHLC không hợp lệ theo các phép kiểm tra đã chạy.
2. Có **820 khoảng cách giữa hai bản ghi lớn hơn một phút**. Chưa thể kết luận là lỗi dữ liệu: có thể gồm cuối tuần, ngày lễ, giờ nghỉ broker và thiếu bản ghi thực sự. Không forward-fill các khoảng này.
3. Dữ liệu giá có phần lẻ cần ba chữ số thập phân. Hồ sơ `results/audit.json` có sẵn cũng ghi `Digits=3`, `Point=0.001`, contract size 100. Đây là bằng chứng phụ, **chưa xác minh lại ảnh symbol gốc và thông số broker trong toàn bộ lịch sử**.
4. Theo MQ5, với cấu hình 3 digits, SL ban đầu cách giá vào **42 USD/oz**, TP **5 USD/oz**, ngưỡng spread **nhỏ hơn 0,600 USD/oz**. EA có trailing stop; khi sửa SL thành công, yêu cầu sửa lệnh đặt **TP=0**, tức xóa TP cũ. Vì vậy không thể đánh giá EA bằng mô hình cố định TP 5 / SL 42 đơn giản.
5. Mặc định `RiskFive` **không** định cỡ lot từ khoản lỗ thực tế đến SL. Cần kiểm định rủi ro bằng tick value/contract size, commission, trượt giá và lot tối thiểu thay vì chỉ tin tên chế độ “5%”.
6. **Chưa có cơ sở kết luận EA có lãi, đạt yêu cầu drawdown hay nên chạy tiền thật.** Muốn hoàn tất yêu cầu phải chạy chính EX5 trong MT5 và lấy báo cáo Strategy Tester cùng nhật ký/deal history.

## 2. Kết quả hiệu suất: chưa có, không phải bằng 0

| Chỉ số | Kết quả |
|---|---|
| Trạng thái chạy EX5 | Chưa chạy — thiếu runtime MT5 |
| Số lệnh | Chưa xác định |
| Lợi nhuận ròng / tỷ suất sinh lời | Chưa xác định |
| Profit factor / expectancy / win rate | Chưa xác định |
| Drawdown equity / balance | Chưa xác định |
| Chuỗi thua / lệnh lỗ lớn nhất | Chưa xác định |
| Commission / swap / slippage đã trả | Chưa xác định |
| Chất lượng mô hình hóa MT5 | Chưa có báo cáo tester |

Trong `audit.json`, các chỉ số này được ghi `null`, không phải `0`. Các báo cáo đã có trong `results/` và `session_results/` nghiên cứu chiến lược khác; không dùng chúng làm kết quả của Imperion Gold.

## 3. Kiểm định dữ liệu

### 3.1. Cấu trúc và tính toàn vẹn

Tệp gồm `time_server,time_utc,open,high,low,close,tick_volume,spread,real_volume`.

| Hạng mục | Kết quả |
|---|---:|
| Số bản ghi | 1.083.283 |
| Giá thấp nhất / cao nhất | 1.973,000 / 5.595,362 |
| Trường rỗng | 0 |
| Timestamp trùng / thời gian đi lùi | 0 / 0 |
| Timestamp có giây khác 0 | 0 |
| OHLC sai cấu trúc hoặc giá không dương | 0 |
| Spread âm | 0 |
| Tick volume nhỏ nhất | 1 |
| Bản ghi có real_volume khác 0 | 0 |
| Nến M30 không rỗng sau nhóm theo mốc 00/30 phút | 36.228 |
| Nến M30 có đủ 30 bản ghi M1 | 34.815 |
| Nến M30 không rỗng nhưng ít hơn 30 bản ghi M1 | 1.413 |

Đây là kiểm tra cấu trúc, không xác nhận dữ liệu khớp giá của nhà cung cấp độc lập hoặc khớp từng tick thực tế. `real_volume=0` không chứng minh không có giao dịch; đây không phải dữ liệu khối lượng sàn đã xác thực.

Hai cột thời gian bằng nhau ở mọi dòng, **không đủ để chứng minh timezone thực là UTC**. Cần xác nhận server time và lịch DST với nơi xuất dữ liệu. Điều này đặc biệt quan trọng vì EA phân lịch theo số nến H1 thực tế trong tuần.

### 3.2. Khoảng trống thời gian

| Khoảng cách giữa hai bản ghi | Số lần |
|---|---:|
| Trên 1 phút đến 10 phút | 92 |
| Trên 10 phút, dưới 6 giờ | 565 |
| Từ 6 giờ trở lên | 163 |
| Tổng | 820 |

Danh sách đầy đủ trong `gaps.csv`. Phải đối chiếu từng khoảng với lịch giao dịch lịch sử. Không được gọi tất cả là “missing data”, cũng không tự tạo nến trong giờ thị trường đóng cửa. Con số 1.413 nến M30 thiếu 30 dòng cũng có thể gồm nến một phần do phiên giao dịch.

### 3.3. Spread và nguy cơ cấu hình sai digits

Giả sử spread trong CSV được lưu bằng **broker points** và `Point=0.001`:

| Thống kê | Points | USD/oz |
|---|---:|---:|
| Min | 44 | 0,044 |
| Trung bình | 136,763 | 0,136763 |
| Trung vị | 112 | 0,112 |
| P90 | 196 | 0,196 |
| P95 | 200 | 0,200 |
| P99 | 255 | 0,255 |
| Max | 2.800 | 2,800 |

Mã nguồn tính `maxSpreadPoints = round(InpMaxSpread × 100) × pointScale`, rồi loại nếu `spread >= maxSpreadPoints`.

- **3 digits:** `pointScale=10`, ngưỡng là **600 points**, tương đương **0,600 USD/oz**. Có **1.082.945/1.083.283 dòng = 99,9688%** qua riêng bộ lọc spread; **338 dòng** bị loại.
- **Nếu nhập sai sang symbol 2 digits nhưng giữ nguyên số spread trong CSV:** ngưỡng còn **60 points**. Chỉ **39.815 dòng = 3,6754%** qua; không dòng nào trong 2025–2026 qua. Đây là **kịch bản sai đơn vị**, không phải kết quả backtest trên symbol 2 digits đúng chuẩn.
- Ở symbol 2 digits đúng chuẩn, 0,600 vẫn tương đương 60 points, nhưng phải đổi lại số points để giữ spread kinh tế tương ứng; không chép nguyên cột spread 3 digits. Đồng thời làm tròn giá về 2 digits còn làm thay đổi dữ liệu giá gốc.

| Năm, theo dữ liệu hiện có | Nến M1 | Spread trung vị (points) | Qua ngưỡng 600 | Tỷ lệ qua |
|---|---:|---:|---:|---:|
| 2023, từ 30/11 | 28.947 | 160 | 28.923 | 99,9171% |
| 2024 | 358.271 | 112 | 357.992 | 99,9221% |
| 2025 | 353.136 | 112 | 353.115 | 99,9941% |
| 2026, đến 18/12 | 342.929 | 168 | 342.915 | 99,9959% |

**Tỷ lệ qua spread không phải tỷ lệ vào lệnh, win rate hay lợi nhuận.** EA còn các điều kiện giờ, RSI, giá kích hoạt, ATR ratio, cooldown và trạng thái vị thế. Spread ghi theo nến cũng chưa được xác minh đại diện cho toàn bộ tick trong phút đó.

## 4. Những gì mã MQ5 đi kèm cho thấy

**Giới hạn:** chưa xác minh EX5 được biên dịch từ đúng MQ5 này. Các nhận xét sau chỉ áp dụng chắc chắn cho mã nguồn đã đọc, không phải chứng nhận hành vi binary. Không sửa EA gốc, không giải mã hoặc dịch ngược EX5.

### 4.1. Tín hiệu và lịch hoạt động

- Có **148 setup** theo giờ giao dịch trong tuần; nhiều setup có thể dùng cùng một giờ. Thứ tự setup có ý nghĩa.
- RSI, ATR và vùng high/low đều dùng **M30**, kể cả khi gắn nhầm EA sang chart khác. Vẫn nên chạy tester đúng M30 theo hướng dẫn.
- RSI và ATR đọc **nến đang hình thành, shift 0** (`ReadIndicator`, dòng 254–269). Sáu setup có vùng high/low bắt đầu ở shift 0. Chỉ đánh giá trên nến đóng sẽ làm thay đổi chiến lược; không phải bản sao nguyên trạng của EA.
- `TradingHour` đếm **nến H1 thực tế từ đầu nến W1**, không phải công thức cố định “thứ × 24 + giờ” (dòng 281–293). Sai lịch phiên hoặc tự thêm nến có thể dịch toàn bộ lịch setup.
- Mở lệnh trong ngày làm việc, từ **00:11 đến trước 22:55** theo `TimeCurrent` và còn phải qua `BrokerSession` (dòng 296–319). Đây là hạn chế **vào lệnh**, không phải quy tắc đóng hết vị thế lúc 22:55.
- Khi tick bắt đầu có vị thế được quản lý, `OnTick` chỉ trailing; nếu không có mới kiểm tra vào lệnh. Có các kiểm tra lệnh vừa mở và cooldown khoảng 5 phút quanh lần vào/thoát. Không thấy cơ chế nhân lot theo chuỗi thua trong `Lots()`; điều này không thay thế kiểm thử lịch sử và tình huống lỗi.

### 4.2. SL, TP và trailing

Với `Digits=3`, `Point=0.001`, `pointScale=10`:

- SL ban đầu: `4200 × 10 × 0.001 = 42 USD/oz`.
- TP ban đầu: `500 × 10 × 0.001 = 5 USD/oz`.
- Trailing tính giá kích hoạt từ **quote phía vào lệnh**, có offset **1 USD/oz**, cộng thành phần lock **0,5 USD/oz**, sau đó còn ràng buộc stops level, freeze level và tick size. Không nên diễn giải giản lược thành trailing cách giá cố định 0,5 USD/oz trong mọi điều kiện.
- `PositionModify(ticket, next, 0)` yêu cầu **xóa TP** khi cập nhật trailing (dòng 529–583). Cần xác nhận đây là chủ đích thiết kế.
- Nếu hoàn toàn bỏ trailing và giả sử chỉ có hai kết quả +5/−42 trước phí, win rate hòa vốn là `42/(42+5) = 89,36%`. **Đây chỉ là minh họa tỷ lệ payoff, không phải win rate hòa vốn thực của EA có trailing.**

Vì tín hiệu và trailing phụ thuộc đường đi trong nến, “1 minute OHLC” phù hợp chạy sàng lọc theo hướng dẫn nhưng không chứng minh hiệu suất theo tick thật. CSV OHLC không chứa thứ tự Bid/Ask thực trong phút và không thể tự biến thành “Every tick based on real ticks”.

### 4.3. Quản lý vốn

Mặc định `InpLotMode=RiskFive`; công thức trước giới hạn và chuẩn hóa lot là:

`requested_lots = round(0.05 × balance / 5000, 2)`

Ví dụ minh họa, **không phải giao dịch đã chạy**: balance 10.000 USD cho 0,10 lot. Nếu contract size 100 oz/lot và SL cách 42 USD/oz, khoản lỗ danh nghĩa đến SL là `0.10 × 100 × 42 = 420 USD`, tức **4,2% balance**, chưa tính phí/gap/slippage. Không phải chính xác 5%.

`Lots()` dùng balance, làm tròn và ép lên minimum lot (dòng 432–466). Vì vậy vốn nhỏ có thể bị rủi ro lớn hơn tỷ lệ dự kiến. Nhánh `DailyLossRisk` chỉ chuyển một tỷ lệ thành lot; **không thấy bộ ngắt giao dịch độc lập khi lỗ trong ngày chạm ngưỡng** trong luồng giao dịch đã đọc. Không coi tên chế độ này là bảo đảm tuân thủ giới hạn prop firm.

### 4.4. News filter và khác biệt live/tester

- Mặc định `HighImpact`, tránh 2 giờ trước và 1 giờ sau tin.
- Theo lưu ý của người dùng, MT5 tester không có news calendar; không được báo cáo baseline như thể đã tránh tin lịch sử thành công.
- `NewsEnd()` chỉ truy vấn ngày D1 hiện tại, cache 10 phút (dòng 321–359). Trong live cần kiểm thử cửa sổ tin vắt qua nửa đêm và trường hợp API trả lỗi. Khi không lấy được lịch, mã hiện tại có thể không tạo được khoảng chặn tin.
- Bộ lọc này ngăn vào lệnh mới, không đồng nghĩa đóng vị thế đang mở trước tin. Không đồng nhất kết quả tester không lọc tin với kỳ vọng live có lọc tin.

## 5. Quy trình hoàn tất backtest bằng MT5

### 5.1. Chuẩn bị dữ liệu và custom symbol

1. Dùng máy Windows/VPS có MT5 và Strategy Tester; giữ nguyên `Imperion Gold.ex5`. Ghi phiên bản MT5 và hash EA trước khi chạy.
2. Tạo custom symbol, ví dụ `XAUUSD_IMPG`, sao chép thông số từ **đúng broker**: digits, point, tick size/value, contract size, tiền tệ tính lãi/margin, volume min/step/max, leverage/margin mode, stops/freeze levels, sessions, swap và commission. Xác minh EX5 có chấp nhận tên custom symbol không; MQ5 đi kèm dùng `_Symbol`, nhưng binary có thể khác.
3. Giải nén CSV. Khi nhập Bars trong MT5, ánh xạ **`time_server`** sang ngày/giờ; bỏ cột `time_utc` khỏi các trường giá. Nếu hộp nhập yêu cầu Date và Time tách riêng thì tách thành hai cột. Ánh xạ OHLC, tick_volume, volume và spread theo preview của MT5; không nhập nguyên CSV 10 cột mà bỏ qua bước kiểm tra.
4. Khởi đầu dùng **3 digits** theo bằng chứng hiện có; kiểm tra spread 112 points hiển thị thành 0,112, không phải 1,12 hoặc 0,0112. Xác nhận OHLC là Bid từ nguồn xuất; CSV tự nó không ghi cờ Bid/Ask.
5. Không forward-fill giờ đóng cửa. So sánh ngẫu nhiên nhiều nến M1/M30, đầu/cuối phiên và đầu tuần sau import; kiểm tra lịch server/DST.
6. Dùng dữ liệu cuối 2023 làm warm-up; đặt kỳ đánh giá đề xuất từ **01/01/2024 đến hết dữ liệu 18/12/2026**. Kiểm tra tester thực sự có nạp history trước ngày bắt đầu. Không coi dữ liệu 2023 hoặc 2026 là đủ cả năm.

### 5.2. Ma trận chạy, chưa thực hiện trong phiên này

Các giá trị vốn/leverage dưới đây là **cấu hình đề xuất để thống nhất phép so sánh**, không phải thông số tài khoản đã được cung cấp.

| Run | Cấu hình | Mục tiêu |
|---|---|---|
| A — tái lập mặc định | M30, 1 minute OHLC; vốn giả định 10.000 USD, leverage 1:100; `RiskFive`, spread 0.6, BothDirections; news HighImpact mặc định nhưng ghi rõ không hoạt động trong tester | Đo hành vi mặc định EX5 |
| B — đối chiếu news | Giữ A, chỉ đổi news sang Off | Xác nhận việc bật bộ lọc không tạo lọc tin thực trong tester và không có khác biệt bất ngờ |
| C — tách tín hiệu khỏi money management | Giữ thiết lập A/B tương ứng, chỉ đổi FixedLots 0.01 | So sánh chất lượng tín hiệu với lot cố định |
| D — độ nhạy mô hình tick | Lặp cấu hình cần kiểm chứng trên **real Bid/Ask ticks cùng nguồn và cùng giai đoạn**, nếu lấy được | Kiểm tra sai lệch intrabar và trailing |
| E — stress chi phí | Từng cấu hình đã khóa; spread ×1.25 và ×1.5; chi phí/trượt giá theo broker và kịch bản bất lợi | Đo độ bền, không tối ưu theo tập kiểm tra |

Commission, swap, sessions và stop/freeze levels cần xác nhận trước khi diễn giải A–E. Không dùng mặc định 0 phí rồi gọi là lợi nhuận thực. Nếu không có real ticks, phải để Run D ở trạng thái chưa thực hiện; chế độ “Every tick” tổng hợp không phải real ticks.

Visual mode nên bật cho một giai đoạn ngắn để xem dashboard, giờ setup, lệnh vào/ra và thời điểm TP biến mất; có thể tắt khi chạy cả kỳ. Không lấy chỉ số trên dashboard thay cho báo cáo tester chính thức.

### 5.3. Tệp phải xuất và kiểm tra sau chạy

- Report HTML của Strategy Tester, input `.set`, journal/agent log, danh sách deal/order và custom symbol specifications.
- Equity/balance theo thời gian để tính cả drawdown floating, không chỉ drawdown lệnh đã đóng.
- Tách số liệu theo năm/tháng, chiều Buy/Sell, giờ vào, thời gian giữ lệnh và nguyên nhân thoát. Nếu EX5 không xuất setup ID thì không tự gán chắc chắn setup từ thời điểm; cần instrumentation ở bản MQ5 riêng.
- Đối chiếu ít nhất 20 giao dịch mẫu, gồm SL, TP, trailing và giao dịch gần gap/tin lớn. Xác minh SL/TP có đặt đúng khoảng cách và trailing có xóa TP như nguồn hay không.
- Báo cáo profit factor, expectancy sau phí, return, maximum equity DD, recovery factor, chuỗi thua, số lệnh, thời gian giữ và chi phí. Chỉ kết luận khi có dữ liệu đủ.

## 6. Đề xuất cải tiến cần kiểm chứng

Không sửa code EA trong phiên này. Các mục dưới đây là **đề xuất kỹ thuật/thử nghiệm**, chưa được chứng minh làm tăng lợi nhuận.

### Ưu tiên P0 — độ đúng và kiểm soát rủi ro

1. **Khóa đơn vị symbol và chất lượng import.** Ghi rõ spread bằng points hay giá, kiểm tra tick size, server time và sessions. Đây là điều kiện tiên quyết, không phải tham số để tối ưu.
2. **Định cỡ lot từ lỗ đến SL thật.** Dùng `OrderCalcProfit` để ước lượng lỗ của 1 lot từ entry tới SL bằng tiền tài khoản; lot bằng ngân sách rủi ro chia khoản lỗ đó, có dự phòng phí/trượt giá. Làm tròn xuống volume step. Nếu lot an toàn nhỏ hơn minimum hoặc vượt hạn mức còn lại thì bỏ lệnh, không ép lên minimum. Mức rủi ro thử nghiệm thận trọng có thể 0,25–0,5%/lệnh, không phải bảo đảm an toàn hoặc tối ưu.
3. **Thêm daily loss/equity drawdown guard thực sự.** Định nghĩa rõ mốc reset theo server day, tính cả floating P/L và phí; chặn mở mới hoặc xử lý vị thế theo chính sách đã thống nhất. Không suy từ tên `DailyLossRisk` rằng cơ chế này đã tồn tại.
4. **Log quyết định giao dịch.** Ghi setup ID, RSI/ATR, spread, lot, SL/TP, retcode và lý do từ chối. Giữ bản gốc làm baseline; bản có instrumentation phải được ghi phiên bản riêng và đối chiếu.

### Ưu tiên P1 — hành vi cần tách thử nghiệm

5. **Xác nhận chủ đích xóa TP khi trailing.** So sánh bản hiện tại với bản giữ TP; không thay đổi đồng thời trailing, TP và điều kiện vào rồi quy kết hiệu quả cho một thay đổi.
6. **Cấu hình hóa SL/TP/trailing hoặc thử khoảng cách chuẩn hóa ATR.** Chỉ thử sau baseline. Giá và biến động thay đổi lớn qua giai đoạn dữ liệu; chưa có bằng chứng khoảng cách cố định hay ATR tốt hơn.
7. **News filter rõ trạng thái và lỗi.** Live cần xử lý tin vắt ngày, phân biệt “không có tin” với “không tải được lịch”, hiển thị cảnh báo và chính sách fail-open/fail-closed. Nếu nghiên cứu tác động tin lịch sử, dùng lịch lưu trữ hợp lệ và version riêng, không gọi đó là kết quả nguyên bản của EX5.
8. **Kiểm định kỳ vọng sau phí và đuôi lỗ.** Tỷ lệ SL/TP khởi tạo lớn đòi hỏi xem phân phối lãi/lỗ thực, gap/slippage và chuỗi thua; không chọn EA chỉ bằng win rate.

### Ưu tiên P2 — chống overfit

9. Có 148 setup nên rủi ro nhiều bậc tự do đáng được kiểm tra, nhưng số lượng này tự nó không chứng minh overfit. Khóa baseline trước; dùng 2024/2025/2026 để kiểm tra độ ổn định theo thời gian. **Không gọi 2026 là out-of-sample thật** khi chưa biết tác giả từng dùng dữ liệu nào để xây dựng EA.
10. Với mỗi biến thể, chọn tham số trên train, quyết định trên validation, chỉ mở test sau khi khóa lựa chọn; ghi số lượng cấu hình đã thử. Khi dữ liệu đã bị dùng để lựa chọn thì cần forward test mới để có bằng chứng độc lập hơn.
11. So sánh plateau tham số, nhiều broker và real-tick execution; báo cáo khoảng bất định, không chỉ cấu hình tốt nhất. Chỉ cân nhắc loại bớt setup nếu cải thiện giữ được trên dữ liệu chưa dùng chọn mô hình.

## 7. Tệp đính kèm và khả năng truy vết

| Tệp | Nội dung |
|---|---|
| `report_vi.md` | Báo cáo này |
| `report_vi.html` | Bản HTML để đọc trong trình duyệt, cùng nội dung |
| `report_vi.pdf` | Bản PDF A4 để tải xuống/in |
| `verification.json` | Đối chiếu độc lập bằng trình đọc CSV chuẩn; không phải xác minh EX5 |
| `audit.json` | Kết quả kiểm định, giả định, trạng thái NOT_RUN và SHA-256 đầu vào |
| `spread_by_year.csv` | Spread và tỷ lệ qua riêng bộ lọc theo năm |
| `spread_by_month.csv` | Phân rã tương tự theo tháng |
| `gaps.csv` | Toàn bộ 820 khoảng cách lớn hơn một phút, chưa phân loại nguyên nhân |

SHA-256 đầu vào:

- `XAUUSD_M1.csv.gz`: `c7c3fb15c57f41c6d0d0be3a077504967a3bec642f06766525ca364b70b30686`
- `Imperion Gold.ex5`: `869dd4bcca7d5f0131eb797130ff20c0c94897cf7f70755c317d9a748789a9e5`
- `Imperion Gold.mq5`: `dd57e500e049896cfeafc7bd0c35acae4b8dd9594c0cf4b5f9133f17f68acf63`

**Để tiếp tục:** cần máy/VPS chạy MT5, thông số tài khoản/broker và báo cáo tester xuất từ EX5; hoặc người dùng chạy theo mục 5 rồi cung cấp report, `.set` và nhật ký. Hiện tại chưa đưa ra khuyến nghị triển khai tiền thật vì chưa có kết quả backtest native.
