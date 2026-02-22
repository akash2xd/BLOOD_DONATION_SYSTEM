import React, { useState, useEffect } from 'react';
import {
  addKnowledge,
  updateKnowledge,
  deleteKnowledge,
  searchKnowledge,
  ChatbotKnowledge
} from '../services/chatbotService';

interface ChatbotKnowledgeManagerProps {
  isAdmin: boolean;
}

const ChatbotKnowledgeManager: React.FC<ChatbotKnowledgeManagerProps> = ({ isAdmin }) => {
  const [knowledgeList, setKnowledgeList] = useState<ChatbotKnowledge[]>([]);
  const [searchQuery, setSearchQuery] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  
  // Form state
  const [formMode, setFormMode] = useState<'add' | 'edit'>('add');
  const [currentId, setCurrentId] = useState<string | null>(null);
  const [category, setCategory] = useState('');
  const [title, setTitle] = useState('');
  const [content, setContent] = useState('');
  const [keywords, setKeywords] = useState('');
  
  // Categories for dropdown
  const categories = ['overview', 'features', 'navigation', 'faq'];
  
  useEffect(() => {
    if (isAdmin) {
      fetchKnowledge();
    }
  }, [isAdmin]);
  
  const fetchKnowledge = async () => {
    try {
      setLoading(true);
      setError(null);
      
      // Try to fetch all knowledge items by using a broad search
      const results = await searchKnowledge('');
      setKnowledgeList(results);
    } catch (error) {
      console.error('Error fetching knowledge:', error);
      setError('Failed to fetch knowledge base items.');
    } finally {
      setLoading(false);
    }
  };
  
  const handleSearch = async () => {
    try {
      setLoading(true);
      setError(null);
      
      const results = await searchKnowledge(searchQuery);
      setKnowledgeList(results);
    } catch (error) {
      console.error('Error searching knowledge:', error);
      setError('Failed to search knowledge base.');
    } finally {
      setLoading(false);
    }
  };
  
  const handleAdd = async (e: React.FormEvent) => {
    e.preventDefault();
    
    try {
      setLoading(true);
      setError(null);
      
      // Prepare keywords array
      const keywordsArray = keywords
        .split(',')
        .map(k => k.trim())
        .filter(k => k !== '');
      
      if (formMode === 'add') {
        await addKnowledge({
          category,
          title,
          content,
          keywords: keywordsArray
        });
      } else if (formMode === 'edit' && currentId) {
        await updateKnowledge(currentId, {
          category,
          title,
          content,
          keywords: keywordsArray
        });
      }
      
      // Reset form
      setCategory('');
      setTitle('');
      setContent('');
      setKeywords('');
      setFormMode('add');
      setCurrentId(null);
      
      // Refresh the list
      await fetchKnowledge();
    } catch (error) {
      console.error('Error saving knowledge:', error);
      setError('Failed to save knowledge item.');
    } finally {
      setLoading(false);
    }
  };
  
  const handleEdit = (item: ChatbotKnowledge) => {
    setFormMode('edit');
    setCurrentId(item.id);
    setCategory(item.category);
    setTitle(item.title);
    setContent(item.content);
    setKeywords(item.keywords?.join(', ') || '');
  };
  
  const handleDelete = async (id: string) => {
    if (!window.confirm('Are you sure you want to delete this knowledge item?')) {
      return;
    }
    
    try {
      setLoading(true);
      setError(null);
      
      await deleteKnowledge(id);
      
      // Refresh the list
      await fetchKnowledge();
    } catch (error) {
      console.error('Error deleting knowledge:', error);
      setError('Failed to delete knowledge item.');
    } finally {
      setLoading(false);
    }
  };
  
  const handleCancel = () => {
    setFormMode('add');
    setCurrentId(null);
    setCategory('');
    setTitle('');
    setContent('');
    setKeywords('');
  };
  
  if (!isAdmin) {
    return <div className="text-center p-4">You need admin privileges to access this feature.</div>;
  }
  
  return (
    <div className="container mx-auto p-4">
      <h2 className="text-2xl font-bold mb-4">Chatbot Knowledge Base Management</h2>
      
      {error && (
        <div className="bg-red-100 border border-red-400 text-red-700 px-4 py-3 rounded mb-4">
          {error}
        </div>
      )}
      
      {/* Search Bar */}
      <div className="flex mb-6 gap-2">
        <input
          type="text"
          placeholder="Search knowledge base..."
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          className="flex-1 p-2 border rounded"
        />
        <button
          onClick={handleSearch}
          disabled={loading}
          className="bg-blue-500 text-white px-4 py-2 rounded disabled:opacity-50"
        >
          Search
        </button>
        <button
          onClick={fetchKnowledge}
          disabled={loading}
          className="bg-gray-500 text-white px-4 py-2 rounded disabled:opacity-50"
        >
          Reset
        </button>
      </div>
      
      {/* Knowledge Form */}
      <form onSubmit={handleAdd} className="mb-8 p-4 bg-gray-50 rounded-lg border">
        <h3 className="text-xl font-semibold mb-4">
          {formMode === 'add' ? 'Add New Knowledge' : 'Edit Knowledge'}
        </h3>
        
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4 mb-4">
          <div>
            <label className="block mb-1">Category</label>
            <select
              value={category}
              onChange={(e) => setCategory(e.target.value)}
              required
              className="w-full p-2 border rounded"
            >
              <option value="">Select Category</option>
              {categories.map((cat) => (
                <option key={cat} value={cat}>
                  {cat.charAt(0).toUpperCase() + cat.slice(1)}
                </option>
              ))}
            </select>
          </div>
          
          <div>
            <label className="block mb-1">Title</label>
            <input
              type="text"
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              required
              className="w-full p-2 border rounded"
              placeholder="Knowledge title"
            />
          </div>
        </div>
        
        <div className="mb-4">
          <label className="block mb-1">Content</label>
          <textarea
            value={content}
            onChange={(e) => setContent(e.target.value)}
            required
            className="w-full p-2 border rounded"
            rows={5}
            placeholder="Detailed content"
          />
        </div>
        
        <div className="mb-4">
          <label className="block mb-1">Keywords (comma-separated)</label>
          <input
            type="text"
            value={keywords}
            onChange={(e) => setKeywords(e.target.value)}
            className="w-full p-2 border rounded"
            placeholder="keyword1, keyword2, keyword3"
          />
        </div>
        
        <div className="flex gap-2">
          <button
            type="submit"
            disabled={loading}
            className="bg-red-500 hover:bg-red-600 text-white px-4 py-2 rounded disabled:opacity-50"
          >
            {formMode === 'add' ? 'Add Knowledge' : 'Update Knowledge'}
          </button>
          
          {formMode === 'edit' && (
            <button
              type="button"
              onClick={handleCancel}
              className="bg-gray-500 hover:bg-gray-600 text-white px-4 py-2 rounded"
            >
              Cancel
            </button>
          )}
        </div>
      </form>
      
      {/* Knowledge List */}
      <div className="mt-6">
        <h3 className="text-xl font-semibold mb-4">Knowledge Base Items</h3>
        
        {loading ? (
          <div className="text-center p-4">Loading knowledge base...</div>
        ) : knowledgeList.length === 0 ? (
          <div className="text-center p-4">No knowledge items found.</div>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full bg-white border">
              <thead className="bg-gray-100">
                <tr>
                  <th className="py-2 px-4 border">Category</th>
                  <th className="py-2 px-4 border">Title</th>
                  <th className="py-2 px-4 border">Content</th>
                  <th className="py-2 px-4 border">Keywords</th>
                  <th className="py-2 px-4 border">Actions</th>
                </tr>
              </thead>
              <tbody>
                {knowledgeList.map((item) => (
                  <tr key={item.id} className="hover:bg-gray-50">
                    <td className="py-2 px-4 border">{item.category}</td>
                    <td className="py-2 px-4 border">{item.title}</td>
                    <td className="py-2 px-4 border">
                      <div className="max-h-24 overflow-y-auto">
                        {item.content}
                      </div>
                    </td>
                    <td className="py-2 px-4 border">
                      {item.keywords?.join(', ')}
                    </td>
                    <td className="py-2 px-4 border">
                      <div className="flex gap-1">
                        <button
                          onClick={() => handleEdit(item)}
                          className="bg-blue-500 text-white px-2 py-1 rounded text-sm"
                        >
                          Edit
                        </button>
                        <button
                          onClick={() => handleDelete(item.id)}
                          className="bg-red-500 text-white px-2 py-1 rounded text-sm"
                        >
                          Delete
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};

export default ChatbotKnowledgeManager; 