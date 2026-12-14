#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
使用 DeepSeek API 批量为英语词汇表 CSV 补全：
  1. 词根词缀 (etymology)
  2. 派生词 (derivatives)
  3. 词态变化 (inflections)
  4. 同反义词 (syn_ant)

特性：
  - 纯 Python 标准库，零第三方依赖
  - 多线程并发请求，支持 DeepSeek JSON Mode
  - 自动断点续传（JSONL 缓存），中途中断不丢进度
  - 自动检测漏词并补跑，支持先 --limit 50 试跑看效果

用法示例：
  1) 设置环境变量（PowerShell）:
     $env:DEEPSEEK_API_KEY="sk-你的密钥"

  2) 先试跑前 50 个词看效果:
     python enrich_vocab_deepseek.py --limit 50

  3) 全量跑完 6037 个词（12 并发，约 3~6 分钟）:
     python enrich_vocab_deepseek.py --workers 12

  4) 指定自定义输入/输出路径:
     python enrich_vocab_deepseek.py --input "d:\...\六级大纲词汇表(1).csv" --output "六级大纲词汇表_增强版.csv"
"""

import argparse
import csv
import getpass
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple


DEFAULT_BASE_URL = "https://api.deepseek.com/chat/completions"
DEFAULT_MODEL = "deepseek-chat"

SYSTEM_PROMPT = """你是一位精通英语词源学、构词法与中国大学英语六级（CET-6）备考的资深英语词汇专家。
用户会给你一批 JSON 格式的英语单词列表，每条包含 id、word、pos（词性）、meaning（中文释义）。
请为每个单词严格补全以下 4 个字段，并返回合法的 JSON 对象（不要输出任何额外说明或 Markdown 代码块）：

输出 JSON 结构必须严格为：
{
  "items": [
    {
      "id": "原样返回输入中的 id 字符串",
      "word": "原样返回输入中的单词",
      "etymology": "词根词缀拆解与简明中文助记",
      "derivatives": "常见派生词列表",
      "inflections": "词态变化列表",
      "syn_ant": "同义词与反义词"
    }
  ]
}

各字段编写规范（严格遵守，所有字段均为单行纯文本，禁止包含换行符）：
1. etymology（词根词缀）：
   - 按“前缀/词根/后缀(中文义) + ... → 整体助记”格式书写，例如：ab-(离开) + norm(规范) + -al(形容词后缀) → 偏离规范的，即反常的。
   - 若为无明显词根词缀的基础原生词/拟声词，如实写“基础原生词，无明显词根词缀”或简短可靠词源，严禁牵强附会、胡编乱造。
2. derivatives（派生词）：
   - 给出 2~5 个高频同源派生词，附词性和简明中文，用英文分号分隔，例如：abandonment (n. 放弃); abandoned (adj. 被遗弃的)。
   - 若无常见派生词，填“无”。
3. inflections（词态变化）：
   - 动词给出：第三人称单数、过去式、过去分词、现在分词；
   - 可数名词给出：复数；
   - 形容词/副词给出：比较级、最高级（仅在常见时列出）；
   - 格式示例：过去式: abandoned; 过去分词: abandoned; 现在分词: abandoning; 第三人称单数: abandons
   - 若无词态变化（如不可数名词、介词、连词、无比较级副词等），填“无”。
4. syn_ant（同反义词）：
   - 贴合六级核心释义，各给 2~4 个常见同义词和反义词，格式严格为：
     同义词: desert, forsake, give up | 反义词: keep, retain, maintain
   - 若某一项没有合适词汇，对应位置写“无”，如：同义词: shorten, condense | 反义词: 无。

务必确保输入中的每一个 id 都在 items 中完整返回，不得遗漏或合并。"""


def detect_and_read_csv(csv_path: Path) -> Tuple[List[str], List[Dict[str, str]]]:
    """自动兼容 utf-8-sig / utf-8 / gb18030 读取 CSV。"""
    encodings = ["utf-8-sig", "utf-8", "gb18030"]
    last_err: Optional[Exception] = None
    for enc in encodings:
        try:
            with csv_path.open("r", encoding=enc, newline="") as f:
                reader = csv.DictReader(f)
                if not reader.fieldnames:
                    raise ValueError("CSV 文件缺少表头")
                fieldnames = [name.strip() for name in reader.fieldnames]
                rows: List[Dict[str, str]] = []
                for idx, raw_row in enumerate(reader, start=1):
                    row = {k.strip(): (v.strip() if v is not None else "") for k, v in raw_row.items() if k is not None}
                    if not any(row.values()):
                        continue
                    # 确保每行有唯一 id
                    if not row.get("序号"):
                        row["序号"] = str(idx)
                    rows.append(row)
                return fieldnames, rows
        except Exception as e:
            last_err = e
    raise RuntimeError(f"无法读取 CSV 文件 {csv_path}，最后一次错误: {last_err}")


def clean_single_line(text: Any) -> str:
    """清理换行和多余空白，保证 CSV 单行整洁。"""
    if text is None:
        return ""
    s = str(text).replace("\r\n", " ").replace("\n", " ").replace("\r", " ").strip()
    return " ".join(s.split())


def load_cache(cache_path: Path) -> Dict[str, Dict[str, str]]:
    """从 JSONL 缓存加载已完成记录，key 为行唯一标识。"""
    cache: Dict[str, Dict[str, str]] = {}
    if not cache_path.exists():
        return cache
    with cache_path.open("r", encoding="utf-8") as f:
        for line_no, line in enumerate(f, start=1):
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
                key = str(obj.get("key", "")).strip()
                if key:
                    cache[key] = {
                        "词根词缀": clean_single_line(obj.get("词根词缀", "")),
                        "派生词": clean_single_line(obj.get("派生词", "")),
                        "词态变化": clean_single_line(obj.get("词态变化", "")),
                        "同反义词": clean_single_line(obj.get("同反义词", "")),
                    }
            except json.JSONDecodeError:
                print(f"[警告] 缓存文件第 {line_no} 行 JSON 损坏，已跳过。", file=sys.stderr)
    return cache


def make_row_key(row: Dict[str, str], index: int) -> str:
    """生成稳定唯一键：序号::单词。"""
    seq = row.get("序号", str(index))
    word = row.get("单词", "")
    return f"{seq}::{word}"


def call_deepseek_batch(
    batch_items: List[Dict[str, str]],
    api_key: str,
    base_url: str,
    model: str,
    timeout: int,
    max_retries: int,
) -> Tuple[Dict[str, Dict[str, str]], int, int]:
    """
    调用 DeepSeek API 处理一个批次。
    返回: (key -> 4字段字典, prompt_tokens, completion_tokens)
    """
    payload_words = [
        {
            "id": item["key"],
            "word": item["word"],
            "pos": item["pos"],
            "meaning": item["meaning"],
        }
        for item in batch_items
    ]

    user_prompt = (
        "请为以下英语单词逐一补全词根词缀、派生词、词态变化、同反义词，"
        "严格按 JSON 格式返回，不得遗漏任何一条：\n"
        + json.dumps(payload_words, ensure_ascii=False)
    )

    body = {
        "model": model,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": user_prompt},
        ],
        "temperature": 0.2,
        "response_format": {"type": "json_object"},
        "max_tokens": 8192,
    }
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")

    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {api_key}",
    }

    last_error: Optional[Exception] = None
    for attempt in range(1, max_retries + 1):
        try:
            req = urllib.request.Request(base_url, data=data, headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                resp_text = resp.read().decode("utf-8")
            resp_json = json.loads(resp_text)

            usage = resp_json.get("usage", {}) or {}
            prompt_tokens = int(usage.get("prompt_tokens", 0) or 0)
            completion_tokens = int(usage.get("completion_tokens", 0) or 0)

            content = resp_json["choices"][0]["message"]["content"]
            content = content.strip()
            # 兜底剥离可能出现的 markdown 代码块
            if content.startswith("```"):
                lines = content.splitlines()
                if lines and lines[0].startswith("```"):
                    lines = lines[1:]
                if lines and lines[-1].strip() == "```":
                    lines = lines[:-1]
                content = "\n".join(lines).strip()

            parsed = json.loads(content)
            items = parsed.get("items")
            if not isinstance(items, list):
                raise ValueError("返回 JSON 缺少 items 列表")

            valid_keys = {item["key"] for item in batch_items}
            # 同时建立按单词的回退索引，以防模型轻微改写 id
            word_to_keys: Dict[str, List[str]] = {}
            for item in batch_items:
                word_to_keys.setdefault(item["word"].lower(), []).append(item["key"])

            results: Dict[str, Dict[str, str]] = {}
            for entry in items:
                if not isinstance(entry, dict):
                    continue
                entry_id = str(entry.get("id", "")).strip()
                entry_word = str(entry.get("word", "")).strip().lower()

                matched_key: Optional[str] = None
                if entry_id in valid_keys:
                    matched_key = entry_id
                elif entry_word in word_to_keys:
                    for candidate in word_to_keys[entry_word]:
                        if candidate not in results:
                            matched_key = candidate
                            break

                if not matched_key:
                    continue

                results[matched_key] = {
                    "词根词缀": clean_single_line(entry.get("etymology", "")),
                    "派生词": clean_single_line(entry.get("derivatives", "")),
                    "词态变化": clean_single_line(entry.get("inflections", "")),
                    "同反义词": clean_single_line(entry.get("syn_ant", "")),
                }

            if not results:
                raise ValueError("解析后有效记录为空")

            return results, prompt_tokens, completion_tokens

        except urllib.error.HTTPError as e:
            err_body = ""
            try:
                err_body = e.read().decode("utf-8", errors="ignore")[:300]
            except Exception:
                pass
            last_error = RuntimeError(f"HTTP {e.code}: {err_body}")
            # 401/402 等鉴权或余额错误无需重试
            if e.code in (401, 402, 403):
                raise last_error from e
        except Exception as e:
            last_error = e

        if attempt < max_retries:
            backoff = min(2 ** attempt, 20)
            time.sleep(backoff)

    raise RuntimeError(f"批次重试 {max_retries} 次仍失败: {last_error}")


def export_csv(
    output_path: Path,
    orig_fieldnames: List[str],
    rows: List[Dict[str, str]],
    cache: Dict[str, Dict[str, str]],
) -> int:
    """按原始顺序合并缓存并写出 UTF-8-SIG CSV，返回已填充词数。"""
    new_cols = ["词根词缀", "派生词", "词态变化", "同反义词"]
    out_fields = list(orig_fieldnames)
    for col in new_cols:
        if col not in out_fields:
            out_fields.append(col)

    filled_count = 0
    with output_path.open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=out_fields)
        writer.writeheader()
        for idx, row in enumerate(rows, start=1):
            key = make_row_key(row, idx)
            out_row = {col: row.get(col, "") for col in orig_fieldnames}
            enriched = cache.get(key)
            if enriched:
                filled_count += 1
                for col in new_cols:
                    out_row[col] = enriched.get(col, "")
            else:
                for col in new_cols:
                    out_row.setdefault(col, "")
            writer.writerow(out_row)
    return filled_count


def format_duration(seconds: float) -> str:
    seconds = max(0, int(seconds))
    m, s = divmod(seconds, 60)
    h, m = divmod(m, 60)
    if h > 0:
        return f"{h}h{m:02d}m{s:02d}s"
    return f"{m}m{s:02d}s"


def main() -> None:
    parser = argparse.ArgumentParser(
        description="使用 DeepSeek API 为六级词汇 CSV 批量补全词根词缀、派生词、词态变化、同反义词。"
    )
    parser.add_argument(
        "--input",
        default="六级高频词汇表.csv",
        help="输入 CSV 文件路径（默认：当前目录下的 六级高频词汇表.csv）",
    )
    parser.add_argument(
        "--output",
        default="",
        help="输出 CSV 文件路径（默认：在输入文件同目录下生成 *_增强版.csv）",
    )
    parser.add_argument(
        "--cache",
        default="",
        help="断点续传缓存文件路径（默认：输出文件同目录下的 *.cache.jsonl）",
    )
    parser.add_argument(
        "--api-key",
        default="",
        help="DeepSeek API Key（默认读取环境变量 DEEPSEEK_API_KEY）",
    )
    parser.add_argument(
        "--base-url",
        default=os.environ.get("DEEPSEEK_BASE_URL", DEFAULT_BASE_URL),
        help=f"API 接口地址（默认：{DEFAULT_BASE_URL}）",
    )
    parser.add_argument(
        "--model",
        default=DEFAULT_MODEL,
        help=f"模型名称（默认：{DEFAULT_MODEL}）",
    )
    parser.add_argument(
        "--batch-size",
        type=int,
        default=25,
        help="每次请求打包的单词数（默认：25，建议 20~35）",
    )
    parser.add_argument(
        "--workers",
        type=int,
        default=12,
        help="并发线程数（默认：12，DeepSeek 并发限制宽松，建议 8~20）",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=120,
        help="单次请求超时秒数（默认：120）",
    )
    parser.add_argument(
        "--retries",
        type=int,
        default=4,
        help="单批次最大重试次数（默认：4）",
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=0,
        help="仅处理前 N 个单词用于试跑验证（0 表示处理全部）",
    )
    args = parser.parse_args()

    input_path = Path(args.input)
    if not input_path.exists():
        print(f"[错误] 找不到输入文件: {input_path.resolve()}", file=sys.stderr)
        sys.exit(1)

    output_path = Path(args.output) if args.output else input_path.with_name(f"{input_path.stem}_增强版.csv")
    cache_path = Path(args.cache) if args.cache else output_path.with_suffix(".cache.jsonl")

    api_key = (args.api_key or os.environ.get("DEEPSEEK_API_KEY", "")).strip()
    if not api_key:
        try:
            api_key = getpass.getpass("请输入 DeepSeek API Key (输入不回显，直接回车取消): ").strip()
        except Exception:
            api_key = input("请输入 DeepSeek API Key: ").strip()
    if not api_key:
        print("[错误] 未提供 DEEPSEEK_API_KEY，已退出。", file=sys.stderr)
        sys.exit(1)

    print(f"[信息] 读取词表: {input_path}")
    fieldnames, all_rows = detect_and_read_csv(input_path)
    target_rows = all_rows[: args.limit] if args.limit > 0 else all_rows
    total_target = len(target_rows)
    print(f"[信息] 共读取 {len(all_rows)} 个词，本次目标处理 {total_target} 个词。")

    cache = load_cache(cache_path)
    print(f"[信息] 已加载断点缓存: {len(cache)} 条 ({cache_path})")

    cache_lock = threading.Lock()
    stats = {
        "prompt_tokens": 0,
        "completion_tokens": 0,
        "done_batches": 0,
        "failed_batches": 0,
    }
    start_time = time.time()

    def build_pending_items() -> List[Dict[str, str]]:
        pending: List[Dict[str, str]] = []
        for idx, row in enumerate(target_rows, start=1):
            key = make_row_key(row, idx)
            if key not in cache:
                pending.append(
                    {
                        "key": key,
                        "word": row.get("单词", ""),
                        "pos": row.get("词性", ""),
                        "meaning": row.get("中文释义", ""),
                    }
                )
        return pending

    # 最多跑 3 轮（第 1 轮全量，后 2 轮自动补漏）
    max_rounds = 3
    try:
        for round_idx in range(1, max_rounds + 1):
            pending = build_pending_items()
            if not pending:
                print("[完成] 目标范围内所有单词均已处理完毕！")
                break

            # 补漏轮减小 batch_size 提高成功率
            effective_batch_size = args.batch_size if round_idx == 1 else max(10, args.batch_size // 2)
            batches = [
                pending[i : i + effective_batch_size]
                for i in range(0, len(pending), effective_batch_size)
            ]
            print(
                f"\n[第 {round_idx} 轮] 待处理 {len(pending)} 词，拆分为 {len(batches)} 批"
                f"（每批 {effective_batch_size} 词，并发 {args.workers}，模型 {args.model}）..."
            )

            round_done_batches = 0
            round_total_batches = len(batches)
            fatal_error: Optional[Exception] = None

            with ThreadPoolExecutor(max_workers=args.workers) as executor:
                future_to_batch = {
                    executor.submit(
                        call_deepseek_batch,
                        batch,
                        api_key,
                        args.base_url,
                        args.model,
                        args.timeout,
                        args.retries,
                    ): batch
                    for batch in batches
                }

                for future in as_completed(future_to_batch):
                    batch = future_to_batch[future]
                    round_done_batches += 1
                    try:
                        batch_res, p_tok, c_tok = future.result()
                        with cache_lock:
                            with cache_path.open("a", encoding="utf-8") as cf:
                                for k, v in batch_res.items():
                                    cache[k] = v
                                    record = {"key": k, **v}
                                    cf.write(json.dumps(record, ensure_ascii=False) + "\n")
                            stats["prompt_tokens"] += p_tok
                            stats["completion_tokens"] += c_tok
                            stats["done_batches"] += 1
                    except RuntimeError as e:
                        stats["failed_batches"] += 1
                        msg = str(e)
                        print(f"\n[错误] 批次失败 ({batch[0]['word']} 等 {len(batch)} 词): {msg}", file=sys.stderr)
                        if "HTTP 401" in msg or "HTTP 402" in msg or "HTTP 403" in msg:
                            fatal_error = e
                            executor.shutdown(wait=False, cancel_futures=True)
                            break
                    except Exception as e:
                        stats["failed_batches"] += 1
                        print(f"\n[错误] 批次异常: {e}", file=sys.stderr)

                    elapsed = time.time() - start_time
                    done_words = sum(
                        1 for idx, r in enumerate(target_rows, start=1) if make_row_key(r, idx) in cache
                    )
                    rate = round_done_batches / max(elapsed, 0.1)
                    eta = (round_total_batches - round_done_batches) / max(rate, 1e-6)
                    print(
                        f"\r[进度] 第{round_idx}轮 {round_done_batches}/{round_total_batches} 批 | "
                        f"词数 {done_words}/{total_target} | "
                        f"已用 {format_duration(elapsed)} | 预计剩余 {format_duration(eta)} | "
                        f"Tokens(in/out): {stats['prompt_tokens']}/{stats['completion_tokens']}",
                        end="",
                        flush=True,
                    )
            print()
            if fatal_error is not None:
                print("[中止] 检测到鉴权或余额异常，已保存当前所有进度。", file=sys.stderr)
                break
    except KeyboardInterrupt:
        print("\n[中断] 收到用户中断信号，正在保存已完成进度到 CSV...", file=sys.stderr)

    # 导出最终 CSV
    filled = export_csv(output_path, fieldnames, target_rows, cache)
    total_elapsed = time.time() - start_time
    missing = total_target - filled
    print("\n================ 处理汇总 ================")
    print(f"输出文件: {output_path.resolve()}")
    print(f"缓存文件: {cache_path.resolve()}")
    print(f"成功补全: {filled} / {total_target} 词（缺失: {missing} 词）")
    print(f"总耗时  : {format_duration(total_elapsed)}")
    print(f"总Token : 输入 {stats['prompt_tokens']:,} / 输出 {stats['completion_tokens']:,}")
    if missing > 0:
        print("提示：重新运行相同命令会自动从断点继续补全剩余缺失单词。")


if __name__ == "__main__":
    main()
