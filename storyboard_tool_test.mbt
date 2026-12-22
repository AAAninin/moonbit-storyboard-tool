///|
test "parse_timestamp 合法与非法" {
  assert_eq(@storyboard_tool.parse_timestamp("00:00:29,800"), Some(29800))
  assert_eq(@storyboard_tool.parse_timestamp("01:02:03,004"), Some(3723004))
  assert_eq(@storyboard_tool.parse_timestamp("00:00:29.800"), None)
  assert_eq(@storyboard_tool.parse_timestamp("00:00:60,000"), None)
  assert_eq(@storyboard_tool.parse_timestamp("abc"), None)
}

///|
test "format_timestamp 与 format_clock" {
  assert_eq(@storyboard_tool.format_timestamp(29800), "00:00:29,800")
  assert_eq(@storyboard_tool.format_timestamp(3723004), "01:02:03,004")
  assert_eq(@storyboard_tool.format_clock(60208), "1:00.2")
  assert_eq(@storyboard_tool.format_clock(4200), "0:04.2")
}

///|
test "parse_seconds_to_ms" {
  assert_eq(@storyboard_tool.parse_seconds_to_ms("4.2"), Some(4200))
  assert_eq(@storyboard_tool.parse_seconds_to_ms("5"), Some(5000))
  assert_eq(@storyboard_tool.parse_seconds_to_ms("5.50"), Some(5500))
  assert_eq(@storyboard_tool.parse_seconds_to_ms("x"), None)
}

///|
test "parse_srt 基本解析" {
  let srt =
    #|1
    #|00:00:29,800 --> 00:00:31,900
    #|娘，那户人家的灯笼，是白的。
    #|
    #|2
    #|00:00:33,000 --> 00:00:34,600
    #|镜里的是鬼，镜外的是妖。
    #|
  let (subs, errors) = @storyboard_tool.parse_srt(srt)
  assert_eq(errors.length(), 0)
  assert_eq(subs.length(), 2)
  assert_eq(subs[0].start_ms, 29800)
  assert_eq(subs[0].end_ms, 31900)
  assert_eq(subs[1].text, "镜里的是鬼，镜外的是妖。")
}

///|
test "parse_srt 坏块容错" {
  let srt =
    #|1
    #|not-a-time
    #|坏块
    #|
    #|2
    #|00:00:01,000 --> 00:00:02,000
    #|好块
    #|
  let (subs, errors) = @storyboard_tool.parse_srt(srt)
  assert_eq(subs.length(), 1)
  assert_eq(subs[0].index, 2)
  assert_true(errors.length() >= 1)
}

///|
test "validate_subtitles 检出各类问题" {
  let subs : Array[@storyboard_tool.Subtitle] = [
    { index: 1, start_ms: 0, end_ms: 2000, text: "正常", },
    // 与上一条重叠
    { index: 2, start_ms: 1900, end_ms: 3000, text: "重叠", },
    // 间隔过小（50ms）
    { index: 3, start_ms: 3050, end_ms: 4000, text: "间隔小", },
    // 时长过短 + 阅读速度过高
    {
      index: 4,
      start_ms: 5000,
      end_ms: 5200,
      text: "这是一句很长很长的话",
    },
    // 结束早于开始
    { index: 5, start_ms: 6000, end_ms: 5900, text: "倒置", },
    // 时长过长
    { index: 6, start_ms: 7000, end_ms: 16000, text: "长", },
  ]
  let issues = @storyboard_tool.validate_subtitles(
    subs,
    @storyboard_tool.default_config(),
  )
  let kinds : Array[String] = []
  for issue in issues {
    kinds.push(issue.kind)
  }
  assert_true(kinds.contains("overlap"))
  assert_true(kinds.contains("gap_too_small"))
  assert_true(kinds.contains("too_short"))
  assert_true(kinds.contains("reading_speed"))
  assert_true(kinds.contains("end_before_start"))
  assert_true(kinds.contains("too_long"))
}

///|
test "parse_segments 累计时间" {
  let content =
    #|# 分镜清单
    #|01 4.2 白灯笼与红纸
    #|02,5.0,母亲推门
    #|03 4.6 房梁上的女儿
    #|
  let (segments, errors) = @storyboard_tool.parse_segments(content)
  assert_eq(errors.length(), 0)
  assert_eq(segments.length(), 3)
  assert_eq(segments[0].start_ms, 0)
  assert_eq(segments[1].start_ms, 4200)
  assert_eq(segments[2].end_ms, 13800)
  assert_eq(@storyboard_tool.total_duration_ms(segments), 13800)
  assert_eq(segments[1].title, "母亲推门")
}

///|
test "check_dialogue_in_segments 跨段与段外" {
  let (segments, _) = @storyboard_tool.parse_segments(
    "01 4.2 第一段\n02 5.0 第二段\n",
  )
  let subs : Array[@storyboard_tool.Subtitle] = [
    { index: 1, start_ms: 1000, end_ms: 2000, text: "段内", },
    { index: 2, start_ms: 4000, end_ms: 5000, text: "跨段", },
    { index: 3, start_ms: 20000, end_ms: 21000, text: "段外", },
  ]
  let issues = @storyboard_tool.check_dialogue_in_segments(subs, segments)
  assert_eq(issues.length(), 2)
  assert_eq(issues[0].kind, "crosses_segment")
  assert_eq(issues[1].kind, "outside_segments")
}

///|
test "analyze 生成审片清单" {
  let report = @storyboard_tool.analyze(
    "《白灯笼》", "1\n00:00:01,000 --> 00:00:02,500\n娘，我不去。\n",
    "01 4.2 白灯笼与红纸\n",
  )
  assert_true(report.contains("审片清单"))
  assert_true(report.contains("白灯笼与红纸"))
  assert_true(report.contains("娘，我不去。"))
  assert_true(report.contains("未发现问题"))
}
