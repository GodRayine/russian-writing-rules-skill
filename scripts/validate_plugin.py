"""Validate this instruction-only plugin's manifests and packaged references."""
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def load_json(relative):
    return json.loads((ROOT / relative).read_text(encoding='utf-8-sig'))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def main():
    portable = load_json('plugin.json')
    native = load_json('.codex-plugin/plugin.json')
    catalog = load_json('.agents/plugins/marketplace.json')
    require(portable.get('$schema') == 'https://agent-plugins.org/schemas/1.0.0/plugin.schema.json', 'Unexpected portable manifest schema')
    require(portable['name'] == 'russian-writing-rules', 'Unexpected plugin name')
    require(re.fullmatch(r'\d+\.\d+\.\d+', portable['version']), 'Invalid semantic version')
    for field in ('name', 'version', 'description', 'author', 'homepage', 'repository', 'keywords'):
        require(portable[field] == native[field], f'Manifests differ: {field}')
    interface = portable['extensions']['com.openai']['interface']
    require(interface == native['interface'], 'Interface metadata differs')
    for field in ('displayName', 'shortDescription', 'longDescription', 'developerName', 'category'):
        require(isinstance(interface.get(field), str) and interface[field].strip(), f'Missing interface field: {field}')
    require(len(interface['shortDescription']) <= 30, 'Interface subtitle exceeds 30 characters')
    require(isinstance(interface.get('defaultPrompt'), list) and all(isinstance(p, str) and p.strip() for p in interface['defaultPrompt']), 'Invalid default prompts')
    require(interface['defaultPrompt'], 'No default prompts')
    require(native['skills'] == './skills/', 'Unexpected skills discovery path')
    for manifest in (portable, native):
        require(not any(k in manifest for k in ('mcpServers', 'hooks', 'apps')), 'Unexpected executable or external-service component')
    require(len(catalog['plugins']) == 1, 'Expected one plugin in the catalog')
    entry = catalog['plugins'][0]
    require(entry['name'] == portable['name'], 'Catalog plugin name differs')
    require(entry['source'] == {'source': 'local', 'path': './'}, 'Catalog must resolve to this repository root')
    require(entry['category'] == interface['category'], 'Catalog category differs')
    require(entry['policy']['installation'] == 'AVAILABLE', 'Catalog entry is unavailable')

    skills = sorted((ROOT / 'skills').glob('*/SKILL.md'))
    require(len(skills) == 1, 'Expected one discoverable skill')
    skill = skills[0]
    body = skill.read_text(encoding='utf-8')
    require(body.startswith('---\nname: russian-writing-rules\n'), 'Invalid skill frontmatter')
    require('[TODO:' not in body, 'Unfinished skill scaffold')
    require(len(body.splitlines()) < 500, 'Skill entrypoint is too large')
    referenced_files = re.findall(r'\]\((references/[^)]+)\)', body)
    require(len(referenced_files) == 4, 'Expected four discoverable reference files')
    for relative in referenced_files:
        target = (skill.parent / relative).resolve()
        require(target.is_relative_to(skill.parent.resolve()) and target.is_file(), f'Invalid reference path: {relative}')
        text = target.read_text(encoding='utf-8')
        require('\ufffd' not in text, f'Invalid text encoding: {relative}')
        for link in re.findall(r'\]\(([^)#]+\.md)\)', text):
            if not link.startswith(('https://', 'http://')):
                linked = (target.parent / link).resolve()
                require(linked.is_relative_to(skill.parent.resolve()) and linked.is_file(), f'Broken local link: {link}')
    print(f'Plugin {portable["name"]} {portable["version"]}: manifest, catalog, skill and reference checks passed.')


if __name__ == '__main__':
    main()
