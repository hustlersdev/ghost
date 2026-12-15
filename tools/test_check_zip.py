import unittest

import check_zip as c


class Layout(unittest.TestCase):
    def test_one_folder_with_its_toc_passes(self):
        self.assertEqual([], c.problems(["GHOST/", "GHOST/GHOST.toc", "GHOST/Core.lua", "GHOST/UI/Window.lua"]))

    def test_a_file_at_the_root_fails(self):
        self.assertTrue(c.problems(["GHOST/GHOST.toc", "README.md"]))

    def test_a_folder_without_its_own_toc_fails(self):
        self.assertTrue(c.problems(["GHOST/GHOST.toc", "Libs/LibStub.lua"]))

    def test_the_toc_name_is_case_sensitive(self):
        self.assertTrue(c.problems(["GHOST/Ghost.toc", "GHOST/Core.lua"]))

    def test_an_empty_zip_fails(self):
        self.assertTrue(c.problems([]))
