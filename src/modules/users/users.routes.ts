import { Router } from "express";
import { z } from "zod";
import { authenticate, currentUser, requireRole } from "../../middleware/auth.js";
import { parse } from "../../middleware/validate.js";
import { getUser, listUsers, setRole } from "./users.service.js";

export const usersRouter = Router();

usersRouter.use(authenticate);

usersRouter.get("/me", async (req, res) => {
  res.json(await getUser(currentUser(req).id));
});

usersRouter.get("/", requireRole("ADMIN"), async (_req, res) => {
  res.json(await listUsers());
});

const roleSchema = z.object({ role: z.enum(["CUSTOMER", "ADMIN"]) });

usersRouter.patch("/:id/role", requireRole("ADMIN"), async (req, res) => {
  const { role } = parse(roleSchema, req.body);
  res.json(await setRole(req.params.id as string, role));
});
