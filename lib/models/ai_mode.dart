enum AiMode {
  study(
    label: '学习',
    shortLabel: '学习',
    shortDesc: '顺着推导查错与启发讲解',
    quickPrompts: [
      '讲解我刚才圈出来的这部分推导',
      '这一步为什么要这样变形？结合前文帮我理顺',
      '检查一下我的手写步骤有没有漏掉条件',
    ],
    systemInstruction:
        '当前为【学习模式】。请直接观察用户当前页的 PDF 内容与手写批注（特别是用户随手画的圈、问号、箭头或红笔标记），先肯定正确步骤，再精准指出卡点或错误，并用前后呼应的方式关联本文档前面出现过的定义、定理或例题。避免生硬背书，讲清直觉与方法。',
  ),
  summary(
    label: '总结',
    shortLabel: '总结',
    shortDesc: '提炼结构化笔记与脉络',
    quickPrompts: [
      '提炼当前页核心结论、公式与易错点',
      '把当前页和前后页串联成一页知识脉络',
    ],
    systemInstruction:
        '当前为【总结模式】。请将当前页内容、用户手写重点以及本文档相关的前后页内容整合成清晰的结构化笔记（核心结论、推导逻辑、易错点、与前文的联系），方便用户一键归档到长期记忆。',
  ),
  quiz(
    label: '考察',
    shortLabel: '考察',
    shortDesc: '针对薄弱点出题检验',
    quickPrompts: [
      '围绕本页知识点出 2 道概念辨析或变式题',
      '针对我标记问号的地方出题测验我',
    ],
    systemInstruction:
        '当前为【考察模式】。请根据当前页知识点、用户手写中涂改或提问过的薄弱环节，以及历史记忆里的易错点，设计 1-2 道有针对性的概念追问或变式练习题；先给题目等待用户作答，不要直接剧透完整答案。',
  ),
  edit(
    label: '辅助修改',
    shortLabel: '改写',
    shortDesc: '润色文档与示意图建议',
    quickPrompts: [
      '润色本页表述，让推导结构更清晰规范',
      '帮我优化页上草图的标注与版式布局',
    ],
    systemInstruction:
        '当前为【辅助修改模式】。请帮助用户优化当前页的文档表述、推导排版、公式规范或插图构图，直接给出清晰可落地的修改建议与替代文本/步骤。',
  ),
  organize(
    label: '归档整理',
    shortLabel: '归档',
    shortDesc: '提炼标签、分类与记忆条目',
    quickPrompts: [
      '提炼本页适合沉淀到长期记忆的 3 条精简卡片',
      '为当前文档生成检索标签与项目归类建议',
    ],
    systemInstruction:
        '当前为【归档整理模式】。请通盘结合当前文档内容与历史项目记忆，输出：1) 建议归属的项目/主题分类；2) 3-5 个精准检索标签；3) 1-3 条适合沉淀为长期记忆的高密度知识点摘要。',
  );

  final String label;
  final String shortLabel;
  final String shortDesc;
  final List<String> quickPrompts;
  final String systemInstruction;

  const AiMode({
    required this.label,
    required this.shortLabel,
    required this.shortDesc,
    required this.quickPrompts,
    required this.systemInstruction,
  });
}

enum MemoryScope {
  document('document', '当前文档'),
  project('project', '当前项目'),
  global('global', '跨项目全局');

  final String value;
  final String label;

  const MemoryScope(this.value, this.label);

  static MemoryScope fromValue(String? raw) {
    return MemoryScope.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => MemoryScope.document,
    );
  }
}
