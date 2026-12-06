import bcrypt from "bcryptjs";
import { prisma } from "../../lib/prisma.js";
import { conflict, unauthorized } from "../../lib/errors.js";
import { signToken } from "../../lib/jwt.js";
import { publicUserSelect } from "../users/users.service.js";

const SALT_ROUNDS = 10;

export async function register(input: { name: string; email: string; password: string }) {
  const email = input.email.toLowerCase();
  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) throw conflict("EMAIL_TAKEN", "An account with this email already exists");

  // Self-registration always creates a CUSTOMER; admins are promoted by another admin.
  const user = await prisma.user.create({
    data: {
      name: input.name,
      email,
      passwordHash: await bcrypt.hash(input.password, SALT_ROUNDS),
      role: "CUSTOMER",
    },
    select: publicUserSelect,
  });
  return { user, token: signToken({ sub: user.id, role: user.role }) };
}

export async function login(input: { email: string; password: string }) {
  const user = await prisma.user.findUnique({ where: { email: input.email.toLowerCase() } });
  if (!user || !(await bcrypt.compare(input.password, user.passwordHash))) {
    throw unauthorized("Invalid email or password");
  }
  const { passwordHash: _ignored, ...publicUser } = user;
  return { user: publicUser, token: signToken({ sub: user.id, role: user.role }) };
}
