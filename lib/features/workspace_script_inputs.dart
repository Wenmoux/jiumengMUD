// [INPUT]: 同包参数名、原包提示、选项和本次运行输入。
// [OUTPUT]: 启程与试跑共用的参数字段、选项及数值校验。
// [POS]: 脚本任务表单分部，不修改脚本动作或持久存档。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

abstract final class _ScriptInputForm {
  static Widget field(
    String key,
    String? prompt,
    Set<String> inputs,
    Map<String, String> values, {
    ScriptPick? pick,
    bool? mandatory,
    bool busy = false,
    Map<String, String>? activeInputs,
  }) {
    final name = key.split('::').last;
    final prefix = key.substring(0, key.length - name.length);
    const studyFields = ['master', 'skills', 'rounds'];
    final study =
        studyFields.contains(name) &&
        studyFields.every((field) => inputs.contains('$prefix$field'));
    final (label, example) = switch (name.split('.').last) {
      'master' || 'teacher' => ('师傅代号', '例如 duan 或 zhu danchen'),
      'skills' || 'skill' || 'jn' => ('技能列表', '多门用 | 分隔，例如 force|dodge'),
      'jineng' => ('技能代号', '例如 force'),
      'neigong' => ('内功代号', '填写本服的内功代号'),
      'cishu' => ('执行次数', '填写正整数'),
      'qi' => ('气血用量', '例如 10'),
      'id2' => ('目标代号', '填写游戏中的完整代号'),
      'rounds' when study => ('每门次数', '1 至 100 的整数，例如 2'),
      'rounds' => ('循环次数', '例如 2'),
      'wuqi' || 'weapon' => ('装备代号', '例如 sword'),
      'target' => ('目标代号', '例如 xiao er'),
      'topic' => ('询问话题', '例如 工作'),
      'item' => ('物品代号', '例如 ye guo'),
      _ => (name.split('.').last, ''),
    };
    final required = mandatory ?? (pick != null || prompt != null || study);
    final numeric = study && name == 'rounds' || name == 'cishu';
    final cleaned = (pick?.title ?? prompt ?? '')
        .replaceAll(RegExp(r'''^[\s"'“”‘’]+|[\s"'“”‘’:：-]+$'''), '')
        .replaceAll(RegExp(r'@?[\w\u3400-\u9fff]+::'), '');
    final title = cleaned.isEmpty ? label : cleaned;
    final sensitive =
        _sensitivePrompt('$key $title') ||
        RegExp(
          r'验证码|密钥|令牌|token|secret|\bpwd\b',
          caseSensitive: false,
        ).hasMatch('$key $title');
    final current = sensitive ? null : activeInputs?[key];
    if (pick != null && !sensitive) {
      return _ScriptPickField(
        key: ValueKey(('script-pick', key, current)),
        pick: pick,
        title: title,
        busy: busy,
        active: activeInputs != null,
        current: current,
        onSaved: (value) => values[key] = value,
      );
    }
    return TextFormField(
      initialValue: current,
      readOnly: busy,
      obscureText: sensitive,
      enableSuggestions: !sensitive,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: title,
        helperText: [
          if (activeInputs != null)
            current == null ? '本次未填写' : '本次已生效'
          else
            required ? '必填' : '选填',
          if (activeInputs == null && cleaned.isEmpty && example.isNotEmpty)
            example,
        ].join(' · '),
        helperMaxLines: 2,
        errorMaxLines: 2,
        counterText: '',
      ),
      keyboardType: numeric ? TextInputType.number : null,
      maxLength: 256,
      validator: (raw) {
        final value = raw?.trim() ?? '';
        if (value.isEmpty) return required ? '请填写$title' : null;
        if (sensitive) return '任务参数不接受敏感信息';
        if (name == 'cishu' && !RegExp(r'^[1-9][0-9]{0,8}$').hasMatch(value))
          return '请填写正整数';
        if (numeric && name == 'rounds') {
          final count = int.tryParse(value);
          if (count == null ||
              count < 1 ||
              count > 100 ||
              !RegExp(r'^\d{1,3}$').hasMatch(value)) {
            return '$title须为 1 至 100 的整数';
          }
        }
        if (study) {
          if (name == 'master' && RegExp(r'[|,.]').hasMatch(value)) {
            return '请填写一位师傅的完整代号';
          }
          if (name == 'skills' &&
              !RegExp(r'^[\w\u3400-\u9fff-]+(?:\|[\w\u3400-\u9fff-]+)*$')
                  .hasMatch(value)) {
            return '技能代号请用 | 分隔，例如 force|dodge';
          }
        }
        if (RegExp(r'[^\w\u3400-\u9fff .|,-]').hasMatch(value)) {
          return '请填写文字、数字、空格或列表分隔符';
        }
        return null;
      },
      onSaved: (raw) {
        if (sensitive) return;
        final value = raw?.trim() ?? '';
        if (value.isNotEmpty) {
          values[key] = value;
        }
      },
    );
  }
}
