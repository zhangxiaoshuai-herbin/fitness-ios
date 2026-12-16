"""Generate reviewable TestFlight files locally. Never sign, publish or edit the inputs."""

import argparse
from datetime import date
from html import escape
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
FIELDS = ("bundle_id", "integration_name", "pages_base_url", "operator", "support_email", "effective_date")
BEGIN = "  # BEGIN generated ios-testflight"
END = "  # END generated ios-testflight"


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        if key in result or key not in (*FIELDS, "last_build_number"):
            raise ValueError("配置含重复或未知字段。请对照示例，移除密钥、密码和额外字段。")
        result[key] = value
    return result


def valid_host(host):
    labels = host.lower().split(".")
    return (
        len(labels) > 1 and len(host) <= 253
        and all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in labels)
        and re.fullmatch(r"[a-z]{2,}|xn--[a-z0-9-]+", labels[-1])
        and labels[-1] not in {"example", "localhost", "internal", "invalid", "test", "local"}
        and not {"example", "yourdomain", "placeholder"}.intersection(labels)
    )


def load_config(path):
    if path.stat().st_size > 32_768:
        raise ValueError("配置文件过大，请只填写示例中的公开字段。")
    config = json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=unique_fields)
    if not isinstance(config, dict):
        raise ValueError("配置文件应为 JSON 对象。")
    for key in FIELDS:
        value = config.get(key)
        if (not isinstance(value, str) or not value or value != value.strip() or not value.isprintable()
                or any(token in value for token in ("{{", "}}", "$(", "${", "请填写", "待填写"))
                or value.lower() in {"todo", "tbd", "example", "changeme", "placeholder"}
                or re.search(r"(?i)-----BEGIN |(?:password|token|secret|api[_ -]?key)\s*[:=]|github_pat_|ghp_|sk-[\w-]{16,}", value)):
            raise ValueError(f"请填写有效的公开字段 {key}，不要放入占位符或凭据。")
    bundle = config["bundle_id"].lower()
    if (not re.fullmatch(r"[a-z0-9][a-z0-9-]*(?:\.[a-z0-9][a-z0-9-]*)+", bundle)
            or {"example", "fitnessprototype", "yourcompany", "yourbrand", "placeholder"}.intersection(bundle.split("."))
            or bundle.endswith((".tests", ".uitests", ".xctrunner", ".debug"))):
        raise ValueError("请使用已注册的正式 App 的 bundle_id。")
    url = config["pages_base_url"]
    try:
        parts = urlsplit(url)
        port = parts.port
    except ValueError:
        raise ValueError("请检查 pages_base_url 的主机名和端口。") from None
    if (parts.scheme != "https" or not valid_host(parts.hostname or "") or parts.username is not None
            or port == 0 or parts.netloc.endswith(":") or "?" in url or "#" in url
            or not re.fullmatch(r"(?:/[\w.~_-]+)*/?", parts.path, re.ASCII)
            or any(section in {".", ".."} for section in parts.path.split("/"))):
        raise ValueError("pages_base_url 应是公开的 HTTPS 目录地址，不能带登录信息、查询或片段。")
    config["pages_base_url"] = url.rstrip("/")
    user, _, host = config["support_email"].partition("@")
    if not re.fullmatch(r"[\w+-]+(?:\.[\w+-]+)*", user, re.ASCII) or not valid_host(host):
        raise ValueError("请检查 support_email。")
    try:
        day = date.fromisoformat(config["effective_date"])
    except ValueError:
        day = None
    if not day or day.isoformat() != config["effective_date"]:
        raise ValueError("effective_date 应为有效日期，格式为 YYYY-MM-DD。")
    previous = config.setdefault("last_build_number", 0)
    if type(previous) is not int or previous < 0:
        raise ValueError("last_build_number 应为非负整数。")
    return config


def project_yaml(source, config):
    # Only change the three iOS targets. The standalone macOS test target keeps its ID.
    ids = {"Fitness": "", "FitnessTests": ".tests", "FitnessUITests": ".uitests"}
    section = target = None
    lines = source.splitlines(keepends=True)
    for index, line in enumerate(lines):
        if re.match(r"^\w+:", line):
            section = line.split(":")[0]
        if section == "targets":
            if re.match(r"^  \S", line):
                target = line.strip().removesuffix(":")
            if target in ids and line.startswith("        PRODUCT_BUNDLE_IDENTIFIER:"):
                identifier = config["bundle_id"] + ids.pop(target)
                lines[index] = f'        PRODUCT_BUNDLE_IDENTIFIER: "{identifier}"\n'
    source, count = re.subn(r"^    CURRENT_PROJECT_VERSION: .*",
                            f'    CURRENT_PROJECT_VERSION: "{config["last_build_number"] + 1}"',
                            "".join(lines), flags=re.MULTILINE)
    if ids or count != 1:
        raise ValueError("project.yml 中的 iOS 目标或构建号结构已变化，请检查模板。")
    return source


def workflows_yaml(source, template, config):
    # Replace only the section generated on an earlier run, preserving the user's other workflows.
    source = re.sub(rf"^{re.escape(BEGIN)}\n.*?^{re.escape(END)}\n?", "", source, flags=re.M | re.S)
    if (BEGIN in source or END in source or re.search(r"""^  ["']?ios-testflight["']?\s*:""", source, re.M)
            or not re.search(r"^  ios-simulator:", source, re.M)
            or re.findall(r"^[^ #\n].*", source, re.M) != ["workflows:"]):
        raise ValueError("请核对 codemagic.yaml 的 workflows，避免覆盖手工配置的工作流。")
    values = {key: config[key] for key in ("integration_name", "bundle_id", "last_build_number")}
    for name in ("privacy", "support"):
        values[name + "_url"] = f'{config["pages_base_url"]}/{name}.html'
    workflow = template.partition("\nworkflows:\n")[2]
    for name, value in values.items():
        token = '"{{' + name + '}}"'
        if token not in workflow:
            raise ValueError(f"TestFlight 模板缺少 {name}。")
        # JSON double-quoted strings are also YAML scalars, including quotes and backslashes.
        workflow = workflow.replace(token, json.dumps(str(value), ensure_ascii=False))
    if "{{" in workflow or re.search(r"^    triggering:", workflow, re.M):
        raise ValueError("TestFlight 模板含未填字段或自动触发条件。")
    return f"{source.rstrip()}\n{BEGIN}\n{workflow.rstrip()}\n{END}\n"


def render_files(config, root):
    def read(name):
        return (root / name).read_text(encoding="utf-8")

    files = {
        "project.yml": project_yaml(read("project.yml"), config),
        "codemagic.yaml": workflows_yaml(read("codemagic.yaml"), read("codemagic-testflight.example.yaml"), config),
    }
    for name, key, field in (("privacy", "生效日期", "effective_date"), ("support", "支持邮箱", "support_email")):
        filename = f"release-pages/{name}.html"
        page = read(filename)
        for token, value in (("{{运营者名称}}", config["operator"]), ("{{" + key + "}}", config[field])):
            if token not in page:
                raise ValueError(f"请保留 {filename} 的原始页面模板。")
            page = page.replace(token, escape(value, quote=True))
        if "{{" in page:
            raise ValueError(f"{filename} 含未填写字段。")
        files[filename] = page

    return files


def prepare(path, root=ROOT):
    files = render_files(load_config(path), root)
    output = root / "build" / "testflight"
    for directory in (output.parent, output, output / "release-pages"):
        if directory.resolve() != root.resolve() / directory.relative_to(root):
            raise ValueError("输出目录不能指向其他目录。")
    (output / "release-pages").mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as staging:
        for name, content in files.items():
            (Path(staging) / Path(name).name).write_bytes(content.encode("utf-8"))
        for name in files:
            (Path(staging) / Path(name).name).replace(output / name)
    return output


def main():
    parser = argparse.ArgumentParser(description="在 build/testflight 下生成内测配置和可部署页面。不会签名或上传。")
    parser.add_argument("config", nargs="?", type=Path, default=ROOT / "release-config.local.json",
                        help="不含凭据的 JSON 文件，默认为仓库根目录的 release-config.local.json")
    parser.add_argument("--check-online", action="store_true",
                        help="只检查已部署的两页能否匿名打开及内容是否一致，不生成文件")
    args = parser.parse_args()
    if not args.config.is_file():
        parser.exit(1, "找不到配置。请复制 release-config.example.json 为 release-config.local.json，填写公开字段后再运行。\n")
    try:
        if args.check_online:
            from check_release_pages import check_pages
            config = load_config(args.config)
            check_pages(config["pages_base_url"], render_files(config, ROOT))
            print("两个 HTTPS 地址均可匿名读取，页面正文、联系方式和互链与本次配置一致。")
            return
        output = prepare(args.config)
    except (OSError, ValueError) as error:
        parser.exit(1, f"操作失败。{error}\n")
    print(f"已生成 {output}。请核对两份 YAML 并部署 release-pages。源配置未修改，未触发上传。")


if __name__ == "__main__":
    main()
