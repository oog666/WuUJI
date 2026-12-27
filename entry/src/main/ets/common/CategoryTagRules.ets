import { CategoryCatalog } from './Constants';

export interface TagCount {
  tag: string;
  count: number;
}

export function categoryName(value: string): string {
  if (typeof value !== 'string') return '';
  const name = value.trim();
  return name.length <= 32 && !['__proto__', 'constructor', 'prototype'].includes(name) ? name : '';
}

export function isBuiltin(name: string): boolean {
  return CategoryCatalog.ALL.includes(name);
}

export function validDays(days: number): boolean {
  return Number.isInteger(days) && days >= 1 && days <= 365;
}

export function normalizeTags(values: string[]): string[] {
  const tags: string[] = [];
  for (const value of values) {
    if (typeof value !== 'string') continue;
    const tag = value.trim().replace(/^[#\s]+/, '').replace(/\s+/g, ' ').toLowerCase();
    if (tag.length > 0 && tag.length <= 20 && !tags.includes(tag)) tags.push(tag);
    if (tags.length === 10) break;
  }
  return tags;
}

export function encodeTagsJson(values: string[]): string {
  return JSON.stringify(normalizeTags(values));
}

export function decodeTagsJson(json: string = '[]'): string[] {
  try {
    const values = JSON.parse(json) as string[];
    return Array.isArray(values) ? normalizeTags(values) : [];
  } catch {
    return [];
  }
}
