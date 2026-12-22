///|
/// 分镜字幕工具核心库。
///
/// 面向 AI 短片 / 分镜制作流程：解析 SRT 字幕与分镜段落清单，
/// 校验时间轴问题，并生成 Markdown 审片清单。
/// 所有时间内部统一用毫秒（Int）表示，避免浮点误差。

///|
/// 一条字幕。
#derive(Debug, Eq)
pub(all) struct Subtitle {
  index : Int32
  start_ms : Int32
  end_ms : Int32
  text : String
}

///|
/// 一个分镜段落。start_ms / end_ms 由累计时长计算。
#derive(Debug, Eq)
pub(all) struct Segment {
  id : Int32
  title : String
  duration_ms : Int32
  start_ms : Int32
  end_ms : Int32
}

///|
/// 一条校验问题。index 为字幕序号（0 表示整体问题）。
#derive(Debug, Eq)
pub(all) struct Issue {
  index : Int32
  kind : String
  message : String
}

///|
/// 校验阈值。
#derive(Debug, Eq)
pub(all) struct Config {
  min_duration_ms : Int32
  max_duration_ms : Int32
  min_gap_ms : Int32
  max_chars_per_second : Int32
}

///|
pub fn default_config() -> Config {
  {
    min_duration_ms: 400,
    max_duration_ms: 7000,
    min_gap_ms: 80,
    max_chars_per_second: 20,
  }
}

///|
fn is_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}

///|
fn digit_value(ch : Char) -> Int32 {
  ch.to_int() - '0'.to_int()
}

///|
/// 解析非负整数，失败返回 None。
pub fn parse_non_negative_int(s : String) -> Int32? {
  let t = s.trim().to_owned()
  if t.length() == 0 {
    return None
  }
  let mut n = 0
  for ch in t {
    if !is_digit(ch) {
      return None
    }
    n = n * 10 + digit_value(ch)
  }
  Some(n)
}

///|
/// 解析 SRT 时间戳 "HH:MM:SS,mmm" 为毫秒，格式不对返回 None。
pub fn parse_timestamp(s : String) -> Int32? {
  let t = s.trim().to_owned()
  if t.length() != 12 {
    return None
  }
  let chars : Array[Char] = []
  for ch in t {
    chars.push(ch)
  }
  if chars[2] != ':' || chars[5] != ':' || chars[8] != ',' {
    return None
  }
  let nums : Array[Int32] = []
  let positions = [0, 1, 3, 4, 6, 7, 9, 10, 11]
  for i in positions {
    if !is_digit(chars[i]) {
      return None
    }
    nums.push(digit_value(chars[i]))
  }
  let hours = nums[0] * 10 + nums[1]
  let minutes = nums[2] * 10 + nums[3]
  let seconds = nums[4] * 10 + nums[5]
  let millis = nums[6] * 100 + nums[7] * 10 + nums[8]
  if minutes >= 60 || seconds >= 60 {
    return None
  }
  Some(((hours * 60 + minutes) * 60 + seconds) * 1000 + millis)
}

///|
fn pad2(n : Int32) -> String {
  if n < 10 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn pad3(n : Int32) -> String {
  if n < 10 {
    "00" + n.to_string()
  } else if n < 100 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
/// 毫秒格式化为 "HH:MM:SS,mmm"。
pub fn format_timestamp(ms : Int32) -> String {
  let total_seconds = ms / 1000
  let millis = ms % 1000
  let seconds = total_seconds % 60
  let minutes = total_seconds / 60 % 60
  let hours = total_seconds / 3600
  pad2(hours) + ":" + pad2(minutes) + ":" + pad2(seconds) + "," + pad3(millis)
}

///|
/// 毫秒格式化为审片清单用的 "M:SS.s"。
pub fn format_clock(ms : Int32) -> String {
  let total_seconds = ms / 1000
  let tenth = ms % 1000 / 100
  let seconds = total_seconds % 60
  let minutes = total_seconds / 60
  minutes.to_string() + ":" + pad2(seconds) + "." + tenth.to_string()
}

///|
fn split_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  for line in s.split("\n") {
    out.push(line.trim_end(chars="\r").to_owned())
  }
  out
}

///|
fn join_lines(lines : Array[String]) -> String {
  let mut out = ""
  for i, line in lines {
    if i > 0 {
      out = out + "\n"
    }
    out = out + line
  }
  out
}

///|
/// 解析 SRT 全文。返回 (字幕列表, 解析错误列表)。
/// 容错策略：坏块记入错误列表并跳过，不中断整体解析。
pub fn parse_srt(content : String) -> (Array[Subtitle], Array[String]) {
  let subtitles : Array[Subtitle] = []
  let errors : Array[String] = []
  let lines = split_lines(content)
  let mut i = 0
  while i < lines.length() {
    while i < lines.length() && lines[i].trim().to_owned() == "" {
      i = i + 1
    }
    if i >= lines.length() {
      break
    }
    let index_line = lines[i].trim().to_owned()
    i = i + 1
    let index = match parse_non_negative_int(index_line) {
      Some(n) => n
      None => {
        errors.push("无法解析字幕序号: " + index_line)
        while i < lines.length() && lines[i].trim().to_owned() != "" {
          i = i + 1
        }
        continue
      }
    }
    if i >= lines.length() {
      errors.push("字幕 " + index.to_string() + " 缺少时间行")
      break
    }
    let time_line = lines[i].trim().to_owned()
    i = i + 1
    let parts : Array[String] = []
    for part in time_line.split("-->") {
      parts.push(part.trim().to_owned())
    }
    if parts.length() != 2 {
      errors.push(
        "字幕 " + index.to_string() + " 时间行格式错误: " + time_line,
      )
      while i < lines.length() && lines[i].trim().to_owned() != "" {
        i = i + 1
      }
      continue
    }
    let start = parse_timestamp(parts[0])
    let end = parse_timestamp(parts[1])
    if start is None || end is None {
      errors.push(
        "字幕 " + index.to_string() + " 时间戳格式错误: " + time_line,
      )
      while i < lines.length() && lines[i].trim().to_owned() != "" {
        i = i + 1
      }
      continue
    }
    let text_lines : Array[String] = []
    while i < lines.length() && lines[i].trim().to_owned() != "" {
      text_lines.push(lines[i])
      i = i + 1
    }
    subtitles.push({
      index,
      start_ms: start.unwrap(),
      end_ms: end.unwrap(),
      text: join_lines(text_lines),
    })
  }
  (subtitles, errors)
}

///|
/// 校验字幕时间轴：结束>开始、单条时长、重叠、间隔、阅读速度。
pub fn validate_subtitles(
  subtitles : Array[Subtitle],
  config : Config,
) -> Array[Issue] {
  let issues : Array[Issue] = []
  for i, sub in subtitles {
    let duration = sub.end_ms - sub.start_ms
    if duration <= 0 {
      issues.push({
        index: sub.index,
        kind: "end_before_start",
        message: "字幕 " +
        sub.index.to_string() +
        " 结束时间不晚于开始时间（" +
        format_timestamp(sub.start_ms) +
        " --> " +
        format_timestamp(sub.end_ms) +
        "）",
      })
    } else {
      if duration < config.min_duration_ms {
        issues.push({
          index: sub.index,
          kind: "too_short",
          message: "字幕 " +
          sub.index.to_string() +
          " 时长过短：" +
          duration.to_string() +
          "ms < " +
          config.min_duration_ms.to_string() +
          "ms",
        })
      }
      if duration > config.max_duration_ms {
        issues.push({
          index: sub.index,
          kind: "too_long",
          message: "字幕 " +
          sub.index.to_string() +
          " 时长过长：" +
          duration.to_string() +
          "ms > " +
          config.max_duration_ms.to_string() +
          "ms",
        })
      }
      let chars = sub.text.length()
      if chars * 1000 > config.max_chars_per_second * duration {
        issues.push({
          index: sub.index,
          kind: "reading_speed",
          message: "字幕 " +
          sub.index.to_string() +
          " 阅读速度过高：" +
          chars.to_string() +
          " 字 / " +
          duration.to_string() +
          "ms，超过 " +
          config.max_chars_per_second.to_string() +
          " 字/秒",
        })
      }
    }
    if i + 1 < subtitles.length() {
      let next = subtitles[i + 1]
      let gap = next.start_ms - sub.end_ms
      if gap < 0 {
        issues.push({
          index: next.index,
          kind: "overlap",
          message: "字幕 " +
          next.index.to_string() +
          " 与上一条重叠 " +
          (-gap).to_string() +
          "ms",
        })
      } else if gap < config.min_gap_ms {
        issues.push({
          index: next.index,
          kind: "gap_too_small",
          message: "字幕 " +
          next.index.to_string() +
          " 与上一条间隔过小：" +
          gap.to_string() +
          "ms < " +
          config.min_gap_ms.to_string() +
          "ms",
        })
      }
    }
  }
  issues
}

///|
/// 解析秒数字符串（如 "4.2"、"5"、"5.50"）为毫秒。
pub fn parse_seconds_to_ms(s : String) -> Int32? {
  let t = s.trim().to_owned()
  let parts : Array[String] = []
  for part in t.split(".") {
    parts.push(part.to_owned())
  }
  if parts.length() == 1 {
    match parse_non_negative_int(parts[0]) {
      Some(n) => Some(n * 1000)
      None => None
    }
  } else if parts.length() == 2 {
    let whole = parse_non_negative_int(parts[0])
    let frac_text = parts[1]
    if whole is None || frac_text.length() == 0 || frac_text.length() > 3 {
      return None
    }
    match parse_non_negative_int(frac_text) {
      None => None
      Some(f) => {
        let scale = if frac_text.length() == 1 {
          100
        } else if frac_text.length() == 2 {
          10
        } else {
          1
        }
        Some(whole.unwrap() * 1000 + f * scale)
      }
    }
  } else {
    None
  }
}

///|
/// 解析分镜段落清单。每行："段号 时长秒 标题" 或 "段号,时长秒,标题"。
/// 空行与 # 注释行忽略。段落起止时间按累计时长计算。
pub fn parse_segments(content : String) -> (Array[Segment], Array[String]) {
  let segments : Array[Segment] = []
  let errors : Array[String] = []
  let mut cursor = 0
  for raw_line in split_lines(content) {
    let line = raw_line.trim().to_owned()
    if line == "" || line.has_prefix("#") {
      continue
    }
    let mut normalized = ""
    for ch in line {
      if ch == ',' || ch == '\t' {
        normalized = normalized + " "
      } else {
        normalized = normalized + ch.to_string()
      }
    }
    let tokens : Array[String] = []
    for token in normalized.split(" ") {
      let t = token.trim().to_owned()
      if t != "" {
        tokens.push(t)
      }
    }
    if tokens.length() < 2 {
      errors.push("分镜行格式错误: " + line)
      continue
    }
    let id = parse_non_negative_int(tokens[0])
    let duration = parse_seconds_to_ms(tokens[1])
    if id is None || duration is None {
      errors.push("分镜行段号或时长无法解析: " + line)
      continue
    }
    let mut title = ""
    for j = 2; j < tokens.length(); j = j + 1 {
      if title == "" {
        title = tokens[j]
      } else {
        title = title + " " + tokens[j]
      }
    }
    if title == "" {
      title = "第" + id.unwrap().to_string() + "段"
    }
    segments.push({
      id: id.unwrap(),
      title,
      duration_ms: duration.unwrap(),
      start_ms: cursor,
      end_ms: cursor + duration.unwrap(),
    })
    cursor = cursor + duration.unwrap()
  }
  (segments, errors)
}

///|
/// 全片总时长（毫秒）。
pub fn total_duration_ms(segments : Array[Segment]) -> Int32 {
  let mut total = 0
  for seg in segments {
    total = total + seg.duration_ms
  }
  total
}

///|
/// 找包含某时间点的段落（start <= t < end；最后一段含 end）。
pub fn segment_at(segments : Array[Segment], t_ms : Int32) -> Segment? {
  for i, seg in segments {
    let is_last = i + 1 == segments.length()
    if t_ms >= seg.start_ms &&
      (t_ms < seg.end_ms || (is_last && t_ms <= seg.end_ms)) {
      return Some(seg)
    }
  }
  None
}

///|
/// 检查每条对白是否落在单个分镜段落内。
pub fn check_dialogue_in_segments(
  subtitles : Array[Subtitle],
  segments : Array[Segment],
) -> Array[Issue] {
  let issues : Array[Issue] = []
  if segments.length() == 0 {
    return issues
  }
  for sub in subtitles {
    match segment_at(segments, sub.start_ms) {
      None =>
        issues.push({
          index: sub.index,
          kind: "outside_segments",
          message: "字幕 " +
          sub.index.to_string() +
          " 起点 " +
          format_clock(sub.start_ms) +
          " 不在任何分镜段落内（全片 " +
          format_clock(total_duration_ms(segments)) +
          "）",
        })
      Some(seg) =>
        if sub.end_ms > seg.end_ms {
          issues.push({
            index: sub.index,
            kind: "crosses_segment",
            message: "字幕 " +
            sub.index.to_string() +
            " 跨段：始于第" +
            seg.id.to_string() +
            "段（" +
            seg.title +
            "，止于 " +
            format_clock(seg.end_ms) +
            "），字幕结束于 " +
            format_clock(sub.end_ms),
          })
        }
    }
  }
  issues
}

///|
/// 生成 Markdown 审片清单 + 校验报告。
pub fn render_report(
  title : String,
  segments : Array[Segment],
  subtitles : Array[Subtitle],
  issues : Array[Issue],
) -> String {
  let lines : Array[String] = []
  lines.push("# " + title + " 审片清单")
  lines.push("")
  lines.push(
    "全片总时长 " +
    format_clock(total_duration_ms(segments)) +
    "（" +
    total_duration_ms(segments).to_string() +
    "ms），共 " +
    segments.length().to_string() +
    " 段、" +
    subtitles.length().to_string() +
    " 条字幕。",
  )
  lines.push("")
  lines.push("## 段落时间点")
  lines.push("")
  for seg in segments {
    lines.push(
      "- " +
      format_clock(seg.start_ms) +
      "–" +
      format_clock(seg.end_ms) +
      " 第" +
      pad2(seg.id) +
      "段 " +
      seg.title +
      "（" +
      seg.duration_ms.to_string() +
      "ms）",
    )
  }
  lines.push("")
  lines.push("## 对白字幕")
  lines.push("")
  if subtitles.length() == 0 {
    lines.push("（无字幕）")
  }
  for sub in subtitles {
    let seg_label = match segment_at(segments, sub.start_ms) {
      Some(seg) => "第" + pad2(seg.id) + "段"
      None => "段外"
    }
    lines.push(
      "- " + format_clock(sub.start_ms) + " [" + seg_label + "] " + sub.text,
    )
  }
  lines.push("")
  lines.push("## 校验报告")
  lines.push("")
  if issues.length() == 0 {
    lines.push("未发现问题。")
  } else {
    lines.push("发现 " + issues.length().to_string() + " 个问题：")
    lines.push("")
    for issue in issues {
      lines.push("- [" + issue.kind + "] " + issue.message)
    }
  }
  join_lines(lines) + "\n"
}

///|
/// 一站式：解析 SRT + 分镜清单，汇总所有问题并生成报告。
pub fn analyze(
  title : String,
  srt_content : String,
  segments_content : String,
) -> String {
  let (subtitles, srt_errors) = parse_srt(srt_content)
  let (segments, segment_errors) = parse_segments(segments_content)
  let issues : Array[Issue] = []
  for err in srt_errors {
    issues.push({ index: 0, kind: "srt_parse", message: err, })
  }
  for err in segment_errors {
    issues.push({ index: 0, kind: "segment_parse", message: err, })
  }
  for issue in validate_subtitles(subtitles, default_config()) {
    issues.push(issue)
  }
  for issue in check_dialogue_in_segments(subtitles, segments) {
    issues.push(issue)
  }
  render_report(title, segments, subtitles, issues)
}
