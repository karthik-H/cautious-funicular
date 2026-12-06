import { prisma } from "../../lib/prisma.js";
import { notFound } from "../../lib/errors.js";
import type { Role } from "../../generated/prisma/enums.js";

/** Fields that are safe to return to clients (never the password hash). */
export const publicUserSelect = {
  id: true,
  name: true,
  email: true,
  role: true,
  createdAt: true,
} as const;

export async function getUser(id: string) {
  const user = await prisma.user.findUnique({ where: { id }, select: publicUserSelect });
  if (!user) throw notFound("User not found");
  return user;
}

export function listUsers() {
  return prisma.user.findMany({ select: publicUserSelect, orderBy: { createdAt: "asc" } });
}

export async function setRole(id: string, role: Role) {
  await getUser(id);
  return prisma.user.update({ where: { id }, data: { role }, select: publicUserSelect });
}
